defmodule CaptainNotesWeb.DashboardLiveTest do
  use CaptainNotesWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  test "dashboard redirects without a selected authenticated profile" do
    assert {:error, {:redirect, %{to: "/login"}}} = live(build_conn(), "/alice")
  end

  test "an open live page redirects when authentication expires", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    send(view.pid, :auth_expired)
    assert_redirect(view, "/login")
  end

  defmodule API do
    def children do
      notify(:children)

      case Application.get_env(:captain_notes, :dashboard_test_mode) do
        :failure ->
          {:error, CaptainNotes.Pronote.Error.new(:network)}

        :no_children ->
          {:ok, []}

        mode when mode in [:cycles, :cycle_failure] ->
          {:ok,
           [
             %{
               id: "a",
               name: "Alice",
               week_cycles: %{~D[2026-09-14] => "A", ~D[2026-09-21] => "B"}
             }
           ]}

        :rotating_children ->
          generation = Process.get(:children_generation, 0) + 1
          Process.put(:children_generation, generation)
          {:ok, [%{id: "a-#{generation}", name: "Alice"}]}

        _ ->
          {:ok, [%{id: "a", name: "Alice"}, %{id: "b", name: "Basile"}]}
      end
    end

    def lessons(id, from, to) do
      mode = Application.get_env(:captain_notes, :dashboard_test_mode)

      if (mode == :toussaint && Date.compare(from, ~D[2026-11-02]) == :lt) || mode == :holiday do
        {:ok, []}
      else
        holiday_lessons(id, from, to, mode)
      end
    end

    defp holiday_lessons(id, from, to, mode) do
      if mode == :slow_timetable and from == ~D[2026-09-21] do
        notify({:timetable_pending, self()})

        receive do
          :finish_timetable -> :ok
        end
      end

      if mode in [:cycles, :cycle_failure] do
        notify({:lessons, id, from, to})

        if mode == :cycle_failure and from == ~D[2026-09-21] do
          {:error, CaptainNotes.Pronote.Error.new(:network)}
        else
          cycle = if from == ~D[2026-09-21], do: "B", else: "A"

          {:ok,
           Enum.map([{"Maths", 8}, {"Cours #{cycle}", 9}], fn {subject, hour} ->
             %CaptainNotes.Pronote.Lesson{
               id: subject <> Date.to_iso8601(from),
               child_id: id,
               subject: subject,
               start: NaiveDateTime.new!(from, Time.new!(hour, 0, 0)),
               end: NaiveDateTime.new!(from, Time.new!(hour + 1, 0, 0))
             }
           end)}
        end
      else
        basic_lessons(id, from, to)
      end
    end

    defp basic_lessons(id, from, to) do
      notify({:lessons, id, from, to})

      from =
        if Application.get_env(:captain_notes, :dashboard_test_mode) == :upcoming,
          do: Date.add(from, 3),
          else: from

      if Application.get_env(:captain_notes, :dashboard_test_mode) == :pauses do
        {:ok,
         Enum.map([{~T[10:20:00], ~T[11:15:00]}, {~T[12:55:00], ~T[13:50:00]}], fn {start, ending} ->
           %CaptainNotes.Pronote.Lesson{
             id: Time.to_string(start),
             child_id: id,
             subject: "Maths #{id}",
             start: NaiveDateTime.new!(from, start),
             end: NaiveDateTime.new!(from, ending),
             lunch_window: %{
               start: NaiveDateTime.new!(from, ~T[12:10:00]),
               end: NaiveDateTime.new!(from, ~T[13:50:00])
             }
           }
         end)}
      else
        if Application.get_env(:captain_notes, :dashboard_test_mode) == :empty do
          {:ok, []}
        else
          {:ok,
           [
             %CaptainNotes.Pronote.Lesson{
               id: "course",
               contents:
                 if(Application.get_env(:captain_notes, :dashboard_test_mode) == :lesson_content,
                   do: [
                     %{
                       title: "Fractions",
                       description: "Comparer des fractions",
                       resources: [
                         %{name: "Exercice", type: :link, url: "https://example.org/exercice"}
                       ]
                     }
                   ],
                   else: []
                 ),
               child_id: id,
               subject: "Maths #{id}",
               canceled: Application.get_env(:captain_notes, :dashboard_test_mode) == :canceled,
               start: NaiveDateTime.new!(from, ~T[08:00:00]),
               end: NaiveDateTime.new!(from, ~T[09:00:00])
             }
           ]}
        end
      end
    end

    def homework(id, from, to) do
      notify({:homework, id, from, to})
      Process.put(:homework_revalidated, true)

      if Application.get_env(:captain_notes, :dashboard_test_mode) == :slow_homework do
        notify({:homework_pending, self()})

        receive do
          :finish_homework -> :ok
        end
      end

      case Application.get_env(:captain_notes, :dashboard_test_mode) do
        mode when mode in [:empty, :holiday, :holiday_events_failure] ->
          {:ok, []}

        :upcoming ->
          {:ok,
           Enum.map([1, 3], fn offset ->
             %CaptainNotes.Pronote.Homework{
               id: "task-#{offset}",
               child_id: id,
               subject: "Français",
               date: Date.add(from, offset),
               description: "Lire."
             }
           end)}

        :partial_failure ->
          {:error, CaptainNotes.Pronote.Error.new(:forbidden)}

        _ ->
          {:ok,
           [
             %CaptainNotes.Pronote.Homework{
               id: "task",
               child_id: id,
               subject: "Français #{id}",
               date: from,
               description: "Lire <script>danger</script> le chapitre.",
               resources: [
                 %{name: "Exercices.pdf", url: "https://school.test/exercices.pdf", type: :file}
               ]
             }
           ]}
      end
    end

    def correspondence(id) do
      notify({:correspondence, id})

      case Application.get_env(:captain_notes, :dashboard_test_mode) do
        :empty ->
          {:ok, []}

        :carnet_failure ->
          {:error, CaptainNotes.Pronote.Error.new(:network)}

        :carnet_absences ->
          {:ok,
           [
             CaptainNotes.Pronote.Correspondence.parse(%{
               "N" => "absence",
               "G" => 13,
               "dateDebut" => %{"V" => "28/09/2026 08:10:00"},
               "dateFin" => %{"V" => "28/09/2026 11:15:00"},
               "NbrHeures" => "3h00",
               "justifie" => true,
               "listeMotifs" => %{"V" => [%{"L" => "Rendez-vous"}]}
             })
           ]}

        _ ->
          {:ok,
           for n <- 1..12 do
             CaptainNotes.Pronote.Correspondence.parse(%{
               "N" => "#{id}-#{n}",
               "G" => 46,
               "genreObservation" => 2,
               "L" => "Encouragement #{n}",
               "date" => %{"V" => "28/09/2026"},
               "commentaire" => "Très bon travail de #{id}.\nContinuez ! <script>unsafe</script>",
               "demandeur" => %{"L" => "Mme Martin"}
             })
           end}
      end
    end

    def discussions(id) do
      mode = Application.get_env(:captain_notes, :dashboard_test_mode)

      if mode == :many_messages do
        {:ok,
         for n <- 1..25 do
           %{
             id: "thread-#{id}-#{n}",
             subject: "Message #{n}",
             author: "Professeur",
             date: "28/09/2026",
             unread: 0,
             preview: "Bonjour",
             messages: [
               %{id: "message-#{n}", author: "Professeur", date: "28/09/2026", content: "Bonjour"}
             ]
           }
         end}
      else
        if mode in [:communications, :information_without_acknowledgement] do
          {:ok,
           for kind <- [:discussion, :information, :survey] do
             %{
               id: "#{kind}-#{id}",
               kind: kind,
               acknowledgement_required: kind == :information && mode == :communications,
               acknowledged: false,
               can_acknowledge: kind == :information && mode == :communications,
               subject: "Sujet #{kind}",
               author: "Établissement",
               date: "09/09/2026 11:22:35",
               unread: 1,
               preview: "Contenu",
               messages: [
                 %{
                   id: "entry",
                   author: "Établissement",
                   date: "09/09/2026 11:22:35",
                   content: "Contenu #{kind}",
                   resources: [%{name: "Fichier", url: "https://school.test/file.pdf"}],
                   choices: ["Oui", "Non"]
                 }
               ]
             }
           end}
        else
          if mode == :messages do
            {:ok,
             [
               %{
                 id: "thread-#{id}",
                 subject: "Discussion #{id}",
                 author: "Professeur",
                 date: "18/09/2026",
                 unread: 2,
                 preview: "Bonjour",
                 messages: [
                   %{
                     id: "m1",
                     author: "Professeur",
                     date: "18/09/2026",
                     content: "<script>privé</script>"
                   }
                 ]
               },
               %{
                 id: "other-#{id}",
                 subject: "Autre discussion",
                 author: "Autre professeur",
                 date: "18/09/2026",
                 unread: 0,
                 preview: "Autre contenu",
                 messages: [
                   %{
                     id: "m2",
                     author: "Autre professeur",
                     date: "18/09/2026",
                     content: "Autre contenu"
                   }
                 ]
               }
             ]}
          else
            {:ok, []}
          end
        end
      end
    end

    def parent_discussions do
      notify(:parent_discussions)
      discussions("parent")
    end

    def set_parent_discussion_read(thread, read) do
      notify({:mark_parent_discussion, thread, read})
      {:ok, rows} = discussions("parent")

      {:ok,
       Enum.map(rows, fn row ->
         cond do
           row.id != thread ->
             row

           Map.get(row, :acknowledgement_required, false) ->
             %{row | acknowledged: true, can_acknowledge: false, unread: 0}

           true ->
             %{row | unread: if(read, do: 0, else: 2)}
         end
       end)}
    end

    def set_discussion_read(id, thread, read) do
      notify({:mark_discussion, id, thread, read})
      {:ok, rows} = discussions(id)

      {:ok,
       Enum.map(rows, fn row ->
         cond do
           row.id != thread ->
             row

           Map.get(row, :acknowledgement_required, false) ->
             %{row | acknowledged: true, can_acknowledge: false, unread: 0}

           true ->
             %{row | unread: if(read, do: 0, else: 2)}
         end
       end)}
    end

    def homework_writable?(_child),
      do: Application.get_env(:captain_notes, :dashboard_test_mode) != :no_student

    def set_homework_done(id, task, done) do
      notify({:write_homework, id, task, done})

      case Application.get_env(:captain_notes, :dashboard_test_mode) do
        :requires_homework_read ->
          if Process.get(:homework_revalidated) do
            {:ok, tasks} = homework(id, ~D[2026-09-18], ~D[2026-09-24])
            {:ok, Enum.map(tasks, &%{&1 | done: done})}
          else
            {:error, CaptainNotes.Pronote.Error.new(:stale_homework)}
          end

        :write_failure ->
          {:error, CaptainNotes.Pronote.Error.new(:forbidden)}

        mode ->
          if mode == :slow_write do
            notify({:write_pending, self()})

            receive do
              :finish_write -> :ok
            end
          end

          {:ok, tasks} = homework(id, ~D[2026-09-18], ~D[2026-09-24])
          {:ok, Enum.map(tasks, &%{&1 | done: done})}
      end
    end

    def events(id) do
      notify({:events, id})

      case Application.get_env(:captain_notes, :dashboard_test_mode) do
        :holiday ->
          {:ok, [Application.fetch_env!(:captain_notes, :dashboard_test_holiday)]}

        mode when mode in [:toussaint, :toussaint_with_lessons] ->
          {:ok,
           [
             %CaptainNotes.Pronote.Event{
               id: "toussaint",
               title: "Vacances de la Toussaint",
               start: ~N[2026-10-18 00:00:00],
               end: ~N[2026-11-01 00:00:00]
             }
           ]}

        :empty ->
          {:ok, []}

        :many_events ->
          {:ok,
           for n <- 1..12 do
             %CaptainNotes.Pronote.Event{
               id: "event-#{n}",
               title: "Évènement #{id} #{n}",
               description: "",
               start: ~N[2026-10-05 17:00:00],
               end: ~N[2026-10-05 18:00:00]
             }
           end}

        :rotating_children when id == "a-1" ->
          {:error, CaptainNotes.Pronote.Error.new(:child_not_found)}

        :inaccessible_child ->
          {:error, CaptainNotes.Pronote.Error.new(:child_not_found)}

        mode when mode in [:events_failure, :holiday_events_failure] ->
          {:error, CaptainNotes.Pronote.Error.new(:forbidden)}

        _ ->
          {:ok,
           [
             %CaptainNotes.Pronote.Event{
               id: "event",
               title: "Réunion #{id}",
               description: "Salle 203\n<script>test</script>",
               start: ~N[2026-10-05 17:00:00],
               end: ~N[2026-10-05 18:00:00]
             }
           ]}
      end
    end

    def menus(id, from, to) do
      notify({:menus, id, from, to})

      case Application.get_env(:captain_notes, :dashboard_test_mode) do
        mode when mode in [:empty, :holiday, :holiday_events_failure] ->
          {:ok, []}

        :failure ->
          {:error, CaptainNotes.Pronote.Error.new(:forbidden)}

        _ ->
          {:ok,
           [
             %CaptainNotes.Pronote.Menu{
               id: "meal",
               date: from,
               kind: "Déjeuner",
               courses: [%{label: "Plats", foods: ["Gratin"]}]
             }
           ]}
      end
    end

    def grades(id, period) do
      notify({:grades, id, period})
      mode = Application.get_env(:captain_notes, :dashboard_test_mode)

      report =
        CaptainNotes.Pronote.Grades.parse(%{
          "moyGenerale" => %{"V" => "14,5"},
          "baremeMoyGenerale" => %{"V" => "20"},
          "listeDevoirs" => %{
            "V" => [
              %{
                "N" => "g",
                "note" => %{"V" => "12"},
                "bareme" => %{"V" => "20"},
                "date" => %{"V" => "17/09/2026"},
                "service" => %{"V" => %{"L" => "Maths #{id}"}},
                "moyenne" => %{"V" => "11"},
                "noteMin" => %{"V" => "3"},
                "noteMax" => %{"V" => "19"}
              }
            ]
          },
          "listeServices" => %{
            "V" => [
              %{
                "N" => "m",
                "L" => "Maths #{id}",
                "moyEleve" => %{"V" => "14,5"},
                "baremeMoyEleve" => %{"V" => "20"}
              }
            ]
          }
        })

      report =
        if mode == :sorted_averages do
          [average] = report.averages

          %{
            report
            | averages:
                Enum.map(
                  ["Maths", "français", "Éducation musicale", "Anglais"],
                  &%{average | id: &1, subject: &1}
                )
          }
        else
          report
        end

      case mode do
        :grades_failure ->
          {:error, CaptainNotes.Pronote.Error.new(:forbidden)}

        _ ->
          report = if mode == :empty, do: CaptainNotes.Pronote.Grades.parse(%{}), else: report

          report =
            if mode in [:many_grades, :subject_grades] do
              [grade] = report.grades

              %{
                report
                | grades:
                    for(
                      n <- 1..12,
                      do: %{
                        grade
                        | id: "#{id}-#{period}-#{n}",
                          date: Date.add(~D[2026-09-18], -n)
                      }
                    )
              }
            else
              report
            end

          report =
            if mode == :subject_grades do
              [average] = report.averages
              grade = hd(report.grades)
              score = if period == "semester2", do: "16", else: "14,5"
              average = %{average | score: score, average: "12"}

              history =
                for {index, value} <- [{1, "13"}, {2, score}] do
                  %{
                    id: index,
                    observed_at: DateTime.new!(Date.add(~D[2026-09-01], index), ~T[08:00:00]),
                    data: %{
                      "averages" => [
                        average
                        |> Map.merge(%{id: "rotated-#{index}", score: value})
                        |> Jason.encode!()
                        |> Jason.decode!()
                      ]
                    }
                  }
                end

              report
              |> Map.put(:averages, [average, %{average | id: "other", subject: "Français"}])
              |> Map.put(:grades, [%{grade | id: "other", subject: "Français"} | report.grades])
              |> Map.put(:average_history, history)
            else
              report
            end

          report = if mode == :subject_empty, do: %{report | grades: []}, else: report

          {:ok,
           Map.merge(report, %{
             period: if(period == "semester2", do: "Semestre 2", else: "Semestre 1"),
             periods: ["Semestre 1", "Semestre 2"]
           })}
      end
    end

    defp notify(message) do
      owner = Application.fetch_env!(:captain_notes, :dashboard_test_pid)
      # Distinguish the initial HTTP render from the connected navigation reads.
      send(owner, if(self() == owner, do: {:initial_read, message}, else: message))
    end
  end

  defmodule ChildAPI do
    alias CaptainNotesWeb.DashboardLiveTest.API
    def children, do: {:ok, [%{id: "a", name: "Alice"}]}
    defdelegate lessons(id, from, to), to: API
    defdelegate homework(id, from, to), to: API
    defdelegate events(id), to: API
    defdelegate discussions(id), to: API
    defdelegate homework_writable?(child), to: API
  end

  setup do
    for account <- ["family", "parent-1"] do
      for banner <- CaptainNotes.NotificationBanners.list(account) do
        CaptainNotes.NotificationBanners.dismiss(account, banner["tag"])
      end
    end

    keys = [
      :pronote_client,
      :dashboard_test_pid,
      :dashboard_test_mode,
      :dashboard_test_holiday,
      :today,
      :now
    ]

    previous = Map.new(keys, &{&1, Application.fetch_env(:captain_notes, &1)})
    Application.put_env(:captain_notes, :today, fn -> ~D[2026-09-18] end)
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 12:00:00] end)
    Application.put_env(:captain_notes, :pronote_client, API)
    Application.put_env(:captain_notes, :dashboard_test_pid, self())
    Application.delete_env(:captain_notes, :dashboard_test_mode)

    on_exit(fn ->
      Enum.each(previous, fn
        {key, {:ok, value}} -> Application.put_env(:captain_notes, key, value)
        {key, :error} -> Application.delete_env(:captain_notes, key)
      end)
    end)

    :ok
  end

  test "Toussaint placeholder navigates to the return week and preserves the child", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :toussaint)
    {:ok, view, _} = live(conn, "/basile?week=2026-10-19")
    render_async(view)
    assert has_element?(view, "#school-holiday h3", "C'est les vacances")

    assert has_element?(
             view,
             "#school-holiday time[datetime='2026-11-02']",
             "lundi 2 novembre"
           )

    refute has_element?(view, "#no-lessons")
    view |> element("#holiday-return") |> render_click()
    assert_patch(view, "/basile?week=2026-11-02")
    render_async(view)
    refute has_element?(view, "#school-holiday")
    assert has_element?(view, "#lesson-days", "Maths b")
  end

  test "Toussaint placeholder also replaces the empty daily agenda", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :toussaint)
    Application.put_env(:captain_notes, :today, fn -> ~D[2026-10-20] end)
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-10-20 10:00:00] end)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#school-holiday")
    refute has_element?(view, "#no-lessons-today")
  end

  test "Toussaint event does not hide actual lessons", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :toussaint_with_lessons)
    {:ok, view, _} = live(conn, "/alice?week=2026-10-19")
    render_async(view)
    refute has_element?(view, "#school-holiday")
    assert has_element?(view, "#lesson-days", "Maths a")
  end

  test "each holiday illustration navigates using the dates supplied by Pronote", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :holiday)

    for {title, first, last, week, return_week, kind} <- [
          {"Vacances de Noël", ~N[2026-12-20 00:00:00], ~N[2027-01-03 00:00:00], "2026-12-28",
           "2027-01-04", "christmas"},
          {"Vacances d'hiver", ~N[2027-02-14 00:00:00], ~N[2027-02-28 00:00:00], "2027-02-15",
           "2027-03-01", "winter"},
          {"Vacances de printemps", ~N[2027-04-11 00:00:00], ~N[2027-04-25 00:00:00],
           "2027-04-12", "2027-04-26", "spring"},
          {"Grandes vacances", ~N[2027-07-04 00:00:00], ~N[2027-09-02 00:00:00], "2027-07-05",
           "2027-08-30", "summer"}
        ] do
      Application.put_env(:captain_notes, :dashboard_test_holiday, %CaptainNotes.Pronote.Event{
        id: "holiday",
        title: title,
        start: first,
        end: last
      })

      {:ok, view, _} = live(conn, "/alice?week=#{week}")
      render_async(view)
      assert has_element?(view, "#school-holiday [data-illustration='#{kind}']")
      refute has_element?(view, "#no-lessons")
      view |> element("#holiday-return") |> render_click()
      assert_patch(view, "/alice?week=#{return_week}")
      render_async(view)
      refute has_element?(view, "#school-holiday")
    end
  end

  test "unknown or incomplete holidays use the shared generic placeholder", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :holiday)

    for event <- [
          %CaptainNotes.Pronote.Event{
            id: "unknown",
            title: "Vacances",
            start: ~N[2026-10-18 00:00:00],
            end: ~N[2026-11-01 00:00:00]
          },
          %CaptainNotes.Pronote.Event{
            id: "incomplete",
            title: "Vacances de la Toussaint",
            start: ~N[2026-10-18 00:00:00]
          }
        ] do
      Application.put_env(:captain_notes, :dashboard_test_holiday, event)
      {:ok, view, _} = live(conn, "/alice?week=2026-10-19")
      render_async(view)
      refute has_element?(view, "#school-holiday")
      refute has_element?(view, "#holiday-return")
      assert has_element?(view, "#no-lessons [data-illustration='default']")
    end
  end

  test "empty homework and menu pages share the holiday illustration and keep their section on return",
       %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :holiday)

    Application.put_env(:captain_notes, :dashboard_test_holiday, %CaptainNotes.Pronote.Event{
      id: "christmas",
      title: "Vacances de Noël",
      start: ~N[2026-12-20 00:00:00],
      end: ~N[2027-01-03 00:00:00]
    })

    for {path, container, empty} <- [
          {"devoirs", "#homework-content", "#no-homework"},
          {"menu", "#canteen-content", "#no-menus"}
        ] do
      {:ok, view, _} = live(conn, "/basile/#{path}?week=2026-12-21")
      render_async(view)
      assert has_element?(view, "#{container} #school-holiday[data-holiday='christmas']")

      assert render(view)
             |> LazyHTML.from_document()
             |> LazyHTML.query("#school-holiday")
             |> Enum.count() == 1

      refute has_element?(view, empty)
      view |> element("#holiday-return") |> render_click()
      assert_patch(view, "/basile/#{path}?week=2027-01-04")
      render_async(view)
      refute has_element?(view, "#school-holiday")
      assert has_element?(view, empty)
    end
  end

  test "holiday metadata never hides homework or menus", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :toussaint_with_lessons)

    for {path, content} <- [{"devoirs", "#homework-days"}, {"menu", "#menu-days"}] do
      {:ok, view, _} = live(conn, "/alice/#{path}?week=2026-10-19")
      render_async(view)
      refute has_element?(view, "#school-holiday")
      assert has_element?(view, "#{content} > section")
    end
  end

  test "daily homework and menus require the entire next seven days to be on holiday", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :holiday)

    Application.put_env(:captain_notes, :dashboard_test_holiday, %CaptainNotes.Pronote.Event{
      id: "toussaint",
      title: "Vacances de la Toussaint",
      start: ~N[2026-10-18 00:00:00],
      end: ~N[2026-11-01 00:00:00]
    })

    for {today, on_holiday?} <- [{~D[2026-10-20], true}, {~D[2026-10-30], false}],
        path <- ["devoirs", "menu"] do
      Application.put_env(:captain_notes, :today, fn -> today end)
      Application.put_env(:captain_notes, :now, fn -> NaiveDateTime.new!(today, ~T[10:00:00]) end)
      {:ok, view, _} = live(conn, "/alice/#{path}")
      render_async(view)
      assert has_element?(view, "#school-holiday") == on_holiday?
    end
  end

  test "unavailable holiday metadata does not show an unrelated error on homework or menus", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :holiday_events_failure)

    for {path, empty} <- [{"devoirs", "#no-homework"}, {"menu", "#no-menus"}] do
      {:ok, view, _} = live(conn, "/alice/#{path}?week=2026-10-19")
      render_async(view)
      assert has_element?(view, empty)
      refute has_element?(view, "#school-holiday")
      refute has_element?(view, "#flash-error")
    end
  end

  test "server banners are shared across devices and their buttons use live patches", %{
    conn: conn
  } do
    alias CaptainNotes.NotificationBanners, as: Banners
    {:ok, first, _} = live(conn, "/alice")
    {:ok, second, _} = live(conn, "/alice")
    render_async(first)
    render_async(second)

    Banners.activate("family", "grades", "/alice/notes?period=s1")
    Banners.activate("family", "cancellation", "/basile")
    Banners.activate("parent-1", "grades", "/basile/notes")

    for view <- [first, second] do
      assert has_element?(view, "#notification-banners .notification-banner", "Nouvelles notes")

      assert has_element?(
               view,
               ~s(button[type="button"][phx-click="view-notification"][aria-label="Voir : Nouvelles notes de Alice"])
             )

      assert has_element?(view, ~s(.notification-banner [aria-label="Basile"]))
      refute has_element?(view, ~s(.notification-banner [href]))

      refute has_element?(
               view,
               ~s(.notification-banner [aria-label="Voir : Nouvelles notes de Basile"])
             )
    end

    first
    |> element(
      ~s(button[phx-click="view-notification"][aria-label="Voir : Nouvelles notes de Alice"])
    )
    |> render_click()

    assert_patch(first, "/alice/notes?period=s1")
    render_async(first)
    refute has_element?(second, ".notification-banner", "Nouvelles notes")
    assert has_element?(second, ".notification-banner", "Annulation de cours")

    second |> element(~s([phx-click="dismiss-notification"])) |> render_click()
    refute has_element?(first, ".notification-banner")
    {:ok, reconnected, _} = live(conn, "/alice")
    refute has_element?(reconnected, ".notification-banner")
    assert [_] = Banners.list("parent-1")
  end

  test "banners detected while disconnected appear on the next visit", %{conn: conn} do
    CaptainNotes.NotificationBanners.activate("family", "cancellation", "/basile")
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)

    view
    |> element(~s(.notification-banner button[phx-click="view-notification"]))
    |> render_click()

    assert_patch(view, "/basile")
    assert CaptainNotes.NotificationBanners.list("family") == []
  end

  test "opening notes directly acknowledges only that child's grades across devices", %{
    conn: conn
  } do
    alias CaptainNotes.NotificationBanners, as: Banners
    {:ok, agenda, _} = live(conn, "/alice")
    render_async(agenda)
    Banners.activate("family", "grades", "/alice/notes?period=s1")
    Banners.activate("family", "grades", "/basile/notes")
    Banners.activate("family", "cancellation", "/alice")
    Banners.activate("parent-1", "grades", "/alice/notes")

    {:ok, notes, _} = live(conn, "/alice/notes")
    render_async(notes)

    for view <- [agenda, notes] do
      refute has_element?(view, ~s([aria-label="Voir : Nouvelles notes de Alice"]))
      assert has_element?(view, ~s([aria-label="Voir : Nouvelles notes de Basile"]))
      assert has_element?(view, ~s([aria-label="Voir : Annulation de cours de Alice"]))
    end

    assert [_] = Banners.list("parent-1")
    render_patch(notes, "/alice")
    render_async(notes)
    refute has_element?(notes, ~s([aria-label="Voir : Nouvelles notes de Alice"]))

    render_patch(notes, "/basile/notes")
    render_async(notes)
    refute has_element?(agenda, ~s([aria-label="Voir : Nouvelles notes de Basile"]))
  end

  test "failed notes loading keeps the new grades banner unread", %{conn: conn} do
    CaptainNotes.NotificationBanners.activate("family", "grades", "/alice/notes")
    Application.put_env(:captain_notes, :dashboard_test_mode, :grades_failure)
    {:ok, view, _} = live(conn, "/alice/notes")
    render_async(view)
    assert has_element?(view, ~s([aria-label="Voir : Nouvelles notes de Alice"]))
    assert [_] = CaptainNotes.NotificationBanners.list("family")
  end

  test "initial HTTP render includes the requested page's content", %{conn: conn} do
    for {path, selector, text} <- [
          {"/alice/notes", "#grade-list", "Maths a"},
          {"/alice", "#lesson-days", "Maths a"},
          {"/alice/devoirs", "#homework-days", "Français a"},
          {"/alice/menu", "#menu-days", "Gratin"},
          {"/alice/reglages", "#page-content", "Niveau de zoom"}
        ] do
      html = conn |> get(path) |> html_response(200)
      document = Floki.parse_document!(html)
      assert Floki.find(document, "#page-content[hidden]") == []
      assert document |> Floki.find(selector) |> Floki.text() =~ text
    end

    assert_receive {:initial_read, {:grades, "a", nil}}
  end

  test "notes remain visible immediately on the connected mount", %{conn: conn} do
    {:ok, view, html} = live(conn, "/alice/notes")
    assert html =~ "Moyenne générale"
    assert has_element?(view, "#grade-list", "Maths a")
    refute has_element?(view, "#page-content[hidden]")
  end

  test "initial HTTP message render includes the discussion list", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :messages)
    html = conn |> get("/alice/messages") |> html_response(200)
    assert html =~ "Discussion a"
    assert Floki.find(Floki.parse_document!(html), "#page-content[hidden]") == []
  end

  test "initial errors render a usable error instead of hiding the page", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :grades_failure)
    html = conn |> get("/alice/notes") |> html_response(200)
    document = Floki.parse_document!(html)
    assert Floki.find(document, "#flash-error") != []
    assert Floki.find(document, "#page-content[hidden]") == []
  end

  test "changing timetable weeks preserves recurring lesson identities throughout loading", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :slow_timetable)
    {:ok, view, _} = live(conn, "/alice/timetable")
    assert_receive :children
    assert has_element?(view, ".week-lesson")

    [lesson_id | _] =
      view |> render() |> Floki.parse_document!() |> Floki.attribute(".week-lesson", "id")

    view |> element("#next-week") |> render_click()
    assert_receive {:timetable_pending, reader}
    assert_patch(view, "/alice/timetable?week=2026-09-21")
    assert has_element?(view, "#week-overview .week-grid[aria-busy=true]")
    assert has_element?(view, "#week-overview .week-hours", "8h")
    assert has_element?(view, "#week-overview .week-column", "21/09")
    assert has_element?(view, "#date-navigation")
    assert has_element?(view, "#overview-date-navigation")
    refute has_element?(view, "#page-content[hidden]")
    assert has_element?(view, "##{lesson_id}")
    refute has_element?(view, ".week-empty", "Aucun cours")
    refute_receive :children

    send(reader, :finish_timetable)
    render_async(view)
    assert has_element?(view, "#week-overview .week-grid[aria-busy=false]")
    assert has_element?(view, "##{lesson_id}")
  end

  test "opening timetable from today's agenda keeps the target week selected", %{conn: conn} do
    for {date, monday} <- [
          {~D[2026-09-18], ~D[2026-09-14]},
          {~D[2026-09-19], ~D[2026-09-21]},
          {~D[2026-09-20], ~D[2026-09-21]}
        ] do
      Application.put_env(:captain_notes, :today, fn -> date end)
      {:ok, view, _} = live(conn, "/alice?week=2026-10-05")
      view |> element("#today-view") |> render_click()
      render_async(view)
      view |> element("#open-week-overview") |> render_click()
      assert_patch(view, "/alice/timetable")
      render_async(view)
      assert has_element?(view, "#week-overview .week-column", Calendar.strftime(monday, "%d/%m"))
      assert has_element?(view, "#today-view[aria-pressed=true]")
      assert has_element?(view, "#overview-today-view[aria-pressed=true]")

      html = conn |> get("/alice/timetable") |> html_response(200)
      assert html |> Floki.parse_document!() |> Floki.find("#today-view[aria-pressed=true]") != []
    end
  end

  test "timetable today buttons advance to Monday on both weekend days", %{conn: conn} do
    for date <- [~D[2026-09-19], ~D[2026-09-20]],
        button <- ["#today-view", "#overview-today-view"] do
      Application.put_env(:captain_notes, :today, fn -> date end)
      {:ok, view, _} = live(conn, "/alice/timetable?week=2026-09-14")
      refute has_element?(view, "#{button}[aria-pressed=true]")
      view |> element(button) |> render_click()
      assert_patch(view, "/alice/timetable")
      render_async(view)
      assert has_element?(view, "#week-overview .week-column", "21/09")
      assert has_element?(view, "#today-view[aria-pressed=true]")
      assert has_element?(view, "#overview-today-view[aria-pressed=true]")
      view |> element("#week-overview a[phx-click=close-week-overview]") |> render_click()
      assert_patch(view, "/alice")
      render_async(view)
      assert has_element?(view, "#today-view[aria-pressed=true]")
    end
  end

  test "timetable route renders its content on the initial response and supports navigation", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :cycles)
    html = conn |> get("/alice/timetable?week=2026-09-21") |> html_response(200)
    document = Floki.parse_document!(html)
    assert Floki.find(document, "#week-overview .week-subject") != []
    assert Floki.find(document, "#date-navigation .week-cycle-label") |> Floki.text() =~ "(B)"

    {:ok, view, _} = live(conn, "/alice/timetable?week=2026-09-21")
    assert has_element?(view, "#week-overview-title", "(B)")
    assert has_element?(view, "#nav-agenda[aria-current=page]")
    view |> element("#nav-agenda") |> render_click()
    assert_patch(view, "/alice?week=2026-09-21")
    render_async(view)
    refute has_element?(view, "#week-overview")
    refute has_element?(view, "#date-navigation .week-cycle-label")
    assert has_element?(view, "#open-week-overview")
  end

  test "weekly overview opens its dedicated route for the selected agenda week", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice?week=2026-10-05")
    render_async(view)
    assert has_element?(view, "#lesson-days > section:first-child #open-week-overview")
    view |> element("#open-week-overview") |> render_click()
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-10-05], ~D[2026-10-09]}
    assert has_element?(view, "#week-overview .week-column", "Lundi")
    assert has_element?(view, "#week-overview .week-column", "Vendredi")
    assert has_element?(view, "#week-overview .week-subject", "Maths a")

    assert length(
             view
             |> render()
             |> Floki.parse_document!()
             |> Floki.find("#week-overview .week-column")
           ) == 5

    view |> element("#week-overview a[phx-click=close-week-overview]") |> render_click()
    refute has_element?(view, "#week-overview")
    refute has_element?(view, "#date-navigation .week-cycle-label")
    assert has_element?(view, "#open-week-overview")
  end

  test "weekly overview navigates cycles and dims only the other cycle", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :cycles)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    view |> element("#open-week-overview") |> render_click()
    render_async(view)
    assert has_element?(view, "#week-overview-title", "(A)")
    assert has_element?(view, "#week-overview a.lesson-back-link", "Retour à l’agenda")
    assert has_element?(view, "#overview-today-view[aria-label='Aujourd’hui']")
    assert has_element?(view, "[data-inactive-cycle=B]", "Cours B")
    refute has_element?(view, ".week-lesson-inactive", "Maths")
    assert has_element?(view, ".week-lesson:not(.week-lesson-inactive)", "Cours A")

    view |> element("#next-week") |> render_click()
    render_async(view)
    assert has_element?(view, "#week-overview-title", "(B)")
    assert has_element?(view, "#date-navigation .week-cycle-label", "(B)")
    assert_patch(view, "/alice/timetable?week=2026-09-21")
    assert has_element?(view, "#week-label", "21/09")
    assert has_element?(view, "[data-inactive-cycle=A]", "Cours A")
    assert has_element?(view, ".week-lesson:not(.week-lesson-inactive)", "Cours B")

    view |> element("#previous-week") |> render_click()
    render_async(view)
    assert has_element?(view, "#week-overview-title", "(A)")
    view |> element("#next-week") |> render_click()
    render_async(view)
    view |> element("#today-view") |> render_click()
    render_async(view)
    assert has_element?(view, "#week-overview-title", "(A)")
    assert has_element?(view, "#overview-today-view[aria-pressed=true]")
    view |> element("#week-overview a[phx-click=close-week-overview]") |> render_click()
    assert has_element?(view, "#responsive-header[data-page-url='/alice']")
  end

  test "weekly overview keeps actual lessons if the other cycle cannot load", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :cycle_failure)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    view |> element("#open-week-overview") |> render_click()
    render_async(view)
    assert has_element?(view, ".week-lesson", "Cours A")
    assert has_element?(view, "#week-overview [role=status]", "autre cycle")
    refute has_element?(view, ".week-lesson-inactive")
  end

  test "weekly overview retains cancellation badges", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :canceled)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    view |> element("#open-week-overview") |> render_click()
    render_async(view)
    assert has_element?(view, "#week-overview .week-lesson-canceled .badge", "Annulé")
  end

  test "agenda fetches lessons and urgent homework on connected mount", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/")
    render_async(view)
    assert has_element?(view, "#child-name", "Alice")
    assert has_element?(view, "#timetable #lesson-days", "Maths a")
    assert has_element?(view, "#homework-content[hidden]")
    refute has_element?(view, "#homework script")
    assert_receive :children
    assert_receive {:lessons, "a", from, to}
    assert from == ~D[2026-09-18]
    assert has_element?(view, "#responsive-header[data-page-url='" <> "/alice" <> "']")
    assert has_element?(view, "#today-view[aria-pressed=true]")
    assert has_element?(view, "#next-week")
    assert has_element?(view, "#previous-week")
    refute has_element?(view, "#week-view")
    assert to == ~D[2026-09-18]
    refute_received {:lessons, _, _, _}
    assert_receive {:homework, "a", ~D[2026-09-18], ~D[2026-09-19]}
  end

  test "switching child replaces timetable and reloads on return", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/")
    render_async(view)
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert has_element?(view, "#child-name", "Basile")
    assert has_element?(view, "#lesson-days", "Maths b")

    refute has_element?(view, "#lesson-days", "Maths a")
    refute has_element?(view, "#homework-days", "Français a")
    assert_receive {:lessons, "b", _, _}
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert has_element?(view, "#child-name", "Alice")
    assert_receive {:lessons, "a", _, _}
    assert_receive {:lessons, "a", _, _}
  end

  test "week navigation and refresh fetch data again", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice?week=2026-09-14")
    render_async(view)
    assert_receive {:lessons, "a", from, _}
    view |> element("#next-week") |> render_click()
    render_async(view)
    assert_receive {:lessons, "a", next, _}
    assert next == Date.add(from, 7)
    render_click(view, "refresh", %{})
    render_async(view)
    assert_receive {:lessons, "a", ^next, _}
  end

  test "reopening the page does not reuse cached data", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/")
    render_async(view)
    {:ok, another, _} = live(conn, ~p"/")
    render_async(another)
    assert_receive {:lessons, "a", _, _}
    assert_receive {:lessons, "a", _, _}
  end

  test "shows empty states", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :empty)
    {:ok, view, _} = live(conn, ~p"/")
    render_async(view)
    assert has_element?(view, "#no-lessons-today")
    view |> element("#nav-devoirs") |> render_click()
    render_async(view)
    assert has_element?(view, "#no-homework")
  end

  test "homework errors do not prevent opening the agenda", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :partial_failure)
    {:ok, view, _} = live(conn, ~p"/")
    render_async(view)
    assert has_element?(view, "#lesson-days", "Maths a")
    view |> element("#nav-devoirs") |> render_click()
    render_async(view)
    assert has_element?(view, "#flash-error")
    refute has_element?(view, "#no-homework")
    view |> element("#nav-agenda") |> render_click()
    render_async(view)
    assert has_element?(view, "#lesson-days", "Maths a")
  end

  test "failed initialization can be retried", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :failure)
    {:ok, view, _} = live(conn, ~p"/")
    render_async(view)
    assert has_element?(view, "#flash-error")
    refute has_element?(view, "#no-lessons")
    Application.delete_env(:captain_notes, :dashboard_test_mode)
    view |> element("#retry-error") |> render_click()
    render_async(view)
    refute has_element?(view, "#flash-error")
    assert has_element?(view, "#child-name", "Alice")
  end

  test "a direct URL restores the selected child and week", %{conn: conn} do
    {:ok, view, _} = live(conn, "/basile?week=2026-09-21")
    render_async(view)
    assert has_element?(view, "#child-name", "Basile")
    assert has_element?(view, "#week-label", "du 21/09 au 27/09/2026")
    assert_receive {:lessons, "b", ~D[2026-09-21], ~D[2026-09-27]}
    refute_received {:lessons, "a", _, _}
  end

  test "child and week controls update the URL while retaining the other selection", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice?week=2026-09-14")
    render_async(view)
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    assert_patch(view, "/basile?week=2026-09-14")
    render_async(view)
    view |> element("#next-week") |> render_click()
    assert_patch(view, "/basile?week=2026-09-21")
    render_async(view)
    render_patch(view, "/alice?week=2026-09-14")
    render_async(view)
    assert has_element?(view, "#child-name", "Alice")
    assert has_element?(view, "#week-label", "14/09")
    assert has_element?(view, "#lesson-days", "Maths a")
  end

  test "midweek URLs normalize to Monday without duplicate API reads", %{conn: conn} do
    {:ok, view, _} = live(conn, "/basile?week=2026-09-17")
    render_async(view)

    assert has_element?(
             view,
             "#responsive-header[data-page-url='" <> "/basile?week=2026-09-14" <> "']"
           )

    render_async(view)
    assert_receive {:lessons, "b", ~D[2026-09-14], _}
    refute_received {:lessons, _, _, _}
  end

  test "unknown children and invalid dates fall back to a canonical URL", %{conn: conn} do
    {:ok, view, _} = live(conn, "/unknown?week=invalid")
    render_async(view)
    assert has_element?(view, "#responsive-header[data-page-url='" <> "/alice" <> "']")
    render_async(view)
    assert has_element?(view, "#child-name", "Alice")
    assert_receive {:lessons, "a", ~D[2026-09-18], ~D[2026-09-18]}
    refute_received {:lessons, _, _, _}
  end

  test "today timetable shows weekdays through Friday and advances on weekends", %{conn: conn} do
    for {date, first, last} <- [
          {~D[2026-09-14], ~D[2026-09-14], ~D[2026-09-18]},
          {~D[2026-09-16], ~D[2026-09-16], ~D[2026-09-18]},
          {~D[2026-09-18], ~D[2026-09-18], ~D[2026-09-18]},
          {~D[2026-09-19], ~D[2026-09-21], ~D[2026-09-25]},
          {~D[2026-09-20], ~D[2026-09-21], ~D[2026-09-25]}
        ] do
      Application.put_env(:captain_notes, :today, fn -> date end)
      {:ok, view, _} = live(conn, "/alice")
      render_async(view)
      assert_receive {:lessons, "a", ^first, ^last}

      if Date.day_of_week(date) > 5 do
        refute has_element?(view, "#no-lessons-today")
        refute has_element?(view, "#lesson-days h3", "Aujourd’hui")
        assert has_element?(view, "#lesson-days", "Maths a")
      end
    end
  end

  test "today agenda advances at 18h and skips the weekend", %{conn: conn} do
    for {date, first, last} <- [
          {~D[2026-09-16], ~D[2026-09-17], ~D[2026-09-18]},
          {~D[2026-09-18], ~D[2026-09-21], ~D[2026-09-25]},
          {~D[2026-09-20], ~D[2026-09-21], ~D[2026-09-25]}
        ] do
      Application.put_env(:captain_notes, :today, fn -> date end)
      Application.put_env(:captain_notes, :now, fn -> NaiveDateTime.new!(date, ~T[18:00:00]) end)
      {:ok, view, _} = live(conn, "/alice")
      render_async(view)
      assert_receive {:lessons, "a", ^first, ^last}
      refute has_element?(view, "#no-lessons-today")
    end
  end

  test "an open agenda advances when the clock reaches 18h", %{conn: conn} do
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 17:59:59] end)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-09-18], ~D[2026-09-18]}
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 18:00:00] end)
    send(view.pid, :update_lesson_clock)
    render(view)
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-09-21], ~D[2026-09-25]}
  end

  test "today and week modes retain the child and support browser navigation", %{conn: conn} do
    {:ok, view, _} = live(conn, "/basile?week=2026-09-07")
    render_async(view)
    view |> element("#today-view") |> render_click()
    assert_patch(view, "/basile")
    render_async(view)
    assert_receive {:lessons, "b", ~D[2026-09-18], ~D[2026-09-18]}
    assert has_element?(view, "#lesson-days h3", "Aujourd’hui")

    view |> element("#previous-week") |> render_click()
    assert_patch(view, "/basile?week=2026-09-14")
    render_async(view)
    assert_receive {:lessons, "b", ~D[2026-09-14], ~D[2026-09-20]}
    render_patch(view, "/basile")
    render_async(view)
    assert has_element?(view, "#today-view[aria-pressed=true]")
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    assert_patch(view, "/alice")
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-09-18], ~D[2026-09-18]}
  end

  test "refresh rolls the today range forward after midnight", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    Application.put_env(:captain_notes, :today, fn -> ~D[2026-09-19] end)
    render_click(view, "refresh", %{})
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-09-21], ~D[2026-09-25]}
    assert has_element?(view, "#week-label", "à partir d’aujourd’hui")
    refute has_element?(view, "#week-label", "19/09")
  end

  test "today remains visible without lessons and homework uses relative due dates", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :upcoming)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#lesson-days > section:first-child h3", "Aujourd’hui")
    assert has_element?(view, "#no-lessons-today")
    assert has_element?(view, "#lesson-days > section:last-child h3", "Lundi 21/09")
    view |> element("#nav-devoirs") |> render_click()
    render_async(view)
    assert has_element?(view, "#homework-days > section:first-child h3", "Pour demain")
    assert has_element?(view, "#homework-days > section:last-child h3", "Pour lundi 21/09")
  end

  test "arrows from Thursday open the current Monday or the following Monday", %{conn: conn} do
    Application.put_env(:captain_notes, :today, fn -> ~D[2026-09-17] end)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    view |> element("#previous-week") |> render_click()
    assert_patch(view, "/alice?week=2026-09-14")
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-09-14], ~D[2026-09-20]}
    view |> element("#previous-week") |> render_click()
    assert_patch(view, "/alice?week=2026-09-07")
    render_async(view)
    view |> element("#today-view") |> render_click()
    assert_patch(view, "/alice")
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-09-17], ~D[2026-09-18]}
    view |> element("#next-week") |> render_click()
    assert_patch(view, "/alice?week=2026-09-21")
    render_async(view)
    assert_receive {:lessons, "a", ~D[2026-09-21], ~D[2026-09-27]}
  end

  test "header groups dates and provides section navigation without a refresh button", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    refute has_element?(view, "#refresh")
    assert has_element?(view, "#date-navigation #previous-week")
    assert has_element?(view, "#date-navigation #next-week")
    assert has_element?(view, "#date-navigation #today-view")
    view |> element("#nav-notes") |> render_click()
    render_async(view)
    assert has_element?(view, "#grades-content:not([hidden])")
    assert has_element?(view, "#agenda-content[hidden]")
    refute has_element?(view, "#date-navigation")
    view |> element("#nav-cantine") |> render_click()
    render_async(view)
    assert has_element?(view, "#menu-days", "Gratin")
    assert_receive {:menus, "a", ~D[2026-09-18], ~D[2026-09-24]}
    view |> element("#nav-agenda") |> render_click()
    render_async(view)
    refute has_element?(view, "#agenda-content[hidden]")
    assert has_element?(view, "#lesson-days", "Maths a")
    assert has_element?(view, "#date-navigation")
  end

  test "canteen reloads the selected dates and child and handles empty menus", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    view |> element("#nav-cantine") |> render_click()
    render_async(view)
    view |> element("#next-week") |> render_click()
    render_async(view)
    assert_receive {:menus, "a", ~D[2026-09-21], ~D[2026-09-27]}
    Application.put_env(:captain_notes, :dashboard_test_mode, :empty)
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert_receive {:menus, "b", ~D[2026-09-21], ~D[2026-09-27]}
    assert has_element?(view, "#no-menus")
    Application.put_env(:captain_notes, :dashboard_test_mode, :failure)
    render_click(view, "refresh", %{})
    render_async(view)
    assert has_element?(view, "#flash-error")
    Application.delete_env(:captain_notes, :dashboard_test_mode)
    view |> element("#retry-error") |> render_click()
    render_async(view)
    assert has_element?(view, "#menu-days", "Gratin")
  end

  test "subject averages are alphabetized regardless of case and accents", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :sorted_averages)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    view |> element("#nav-notes") |> render_click()
    html = render_async(view)

    subjects =
      html
      |> Floki.parse_document!()
      |> Floki.find("#subject-averages th")
      |> Enum.map(&(Floki.text(&1) |> String.trim()))

    assert subjects == ["Anglais", "Éducation musicale", "français", "Maths"]
    refute has_element?(view, "#overall-trend")
  end

  test "notes display official averages and reload on period and child changes", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    refute_received {:grades, _, _}
    view |> element("#nav-notes") |> render_click()
    render_async(view)
    assert_receive {:grades, "a", nil}
    assert has_element?(view, "#overall-average", "14,50 / 20")
    assert has_element?(view, "#subject-averages", "Maths a")
    assert has_element?(view, "#grade-list", "Moy. classe : 11")
    assert has_element?(view, "#grade-list", "Min. : 3")
    assert has_element?(view, "#grade-list", "Max. : 19")
    assert has_element?(view, "#grades-content[data-panel=latest]")
    view |> element("#grades-panel-averages") |> render_click()
    assert has_element?(view, "#grades-content[data-panel=averages]")
    assert has_element?(view, "#grades-panel-averages[aria-pressed=true]")
    assert has_element?(view, "#subject-averages", "Maths a")
    view |> element("#grades-panel-latest") |> render_click()
    assert has_element?(view, "#grades-content[data-panel=latest]")
    assert has_element?(view, "#grade-list", "Maths a")
    refute_received {:grades, _, _}
    view |> form("#grade-period-form", %{"period" => "semester2"}) |> render_change()
    render_async(view)
    assert_receive {:grades, "a", "semester2"}
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert_receive {:grades, "b", "semester2"}
    assert has_element?(view, "#grade-list", "Maths b")
    refute has_element?(view, "#grade-list", "Maths a")
  end

  test "a subject row opens its official history and all its grades, then returns without fetching",
       %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :subject_grades)
    url = "/alice/notes?week=2026-09-21&period=semester1"
    key = CaptainNotes.Pronote.Grades.subject_key("Maths a")
    detail_url = "/alice/notes/matiere/#{key}?week=2026-09-21&period=semester1"
    {:ok, view, _} = live(conn, url)
    render_async(view)
    assert_receive {:grades, "a", "semester1"}
    view |> element("#grades-panel-averages") |> render_click()
    view |> element("#show-more-grades") |> render_click()
    assert has_element?(view, "#subject-averages a[href='#{detail_url}']", "Maths a")

    view |> element("#averages-m") |> render_click()
    assert_patch(view, detail_url)
    assert has_element?(view, "#grades-content[hidden]")
    assert has_element?(view, "#subject-title", "Maths a")
    assert has_element?(view, "#subject-average", "14,50 / 20")
    assert has_element?(view, "#class-subject-average", "12,00 / 20")
    assert has_element?(view, "#subject-trend svg[aria-label*='Maths a']")
    assert has_element?(view, "#subject-trend .class-average-trend")
    assert has_element?(view, "#subject-grade-list article:nth-child(12)")
    refute has_element?(view, "#subject-grade-list", "Français")
    refute_received {:grades, _, _}

    view |> element("#subject-breadcrumb a", "Retour aux notes") |> render_click()
    assert_patch(view, url)
    assert has_element?(view, "#grades-content[data-panel=averages]:not([hidden])")
    assert has_element?(view, "#grade-list article:nth-child(10)")
    refute has_element?(view, "#subject-detail")
    refute_received {:grades, _, _}
  end

  test "direct subject links preserve the subject on period changes and clear it on child changes",
       %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :subject_grades)
    key = CaptainNotes.Pronote.Grades.subject_key("Maths a")
    path = "/alice/notes/matiere/#{key}"
    {:ok, view, _} = live(conn, path)
    render_async(view)
    assert has_element?(view, "#responsive-header[data-page-url='#{path}?period=semester1']")
    assert has_element?(view, "#subject-title", "Maths a")
    assert has_element?(view, "#nav-notes[aria-current=page]")
    assert_receive {:grades, "a", nil}
    refute_received {:grades, _, _}

    view |> form("#grade-period-form", %{"period" => "semester2"}) |> render_change()
    render_async(view)
    assert_patch(view, path <> "?period=semester2")
    assert has_element?(view, "#subject-average", "16,00 / 20")
    assert has_element?(view, "#subject-trend-tooltip-1", "16,00 / 20")
    assert_receive {:grades, "a", "semester2"}

    view |> element("#subject-breadcrumb a") |> render_click()
    view |> element("#subject-averages a", "Maths a") |> render_click()
    assert_patch(view, path <> "?period=semester2")
    refute_received {:grades, _, _}

    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert_patch(view, "/basile/notes?period=semester2")
    refute has_element?(view, "#subject-detail")
    assert has_element?(view, "#grade-list", "Maths b")
    refute has_element?(view, "#grade-list", "Maths a")
  end

  test "subject details handle missing history, empty grades, unknown subjects and read failures",
       %{conn: conn} do
    key = CaptainNotes.Pronote.Grades.subject_key("Maths a")
    path = "/alice/notes/matiere/#{key}?period=semester1"
    {:ok, view, _} = live(conn, path)
    render_async(view)
    assert has_element?(view, "#subject-trend-empty")
    refute has_element?(view, "#subject-trend")
    assert has_element?(view, "#subject-grade-list article")

    Application.put_env(:captain_notes, :dashboard_test_mode, :subject_empty)
    view |> form("#grade-period-form", %{"period" => "semester2"}) |> render_change()
    render_async(view)
    assert has_element?(view, "#subject-no-grades")

    render_patch(view, "/alice/notes/matiere/unknown?period=semester2")
    assert has_element?(view, "#subject-not-found")
    assert has_element?(view, "#subject-breadcrumb a")
    refute has_element?(view, "#subject-grade-list")

    Application.put_env(:captain_notes, :dashboard_test_mode, :grades_failure)
    render_patch(view, path)
    render_async(view)
    assert has_element?(view, "#flash-error")
    refute has_element?(view, "#subject-not-found")
    refute has_element?(view, "#subject-average")
    Application.delete_env(:captain_notes, :dashboard_test_mode)
    view |> element("#retry-error") |> render_click()
    render_async(view)
    assert has_element?(view, "#subject-average", "14,50 / 20")
  end

  test "notes reveal five more at a time and reset on period and child changes", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :many_grades)
    {:ok, view, _} = live(conn, "/alice/notes")
    render_async(view)

    assert has_element?(view, "#grade-list article:nth-child(5)")
    refute has_element?(view, "#grade-list article:nth-child(6)")
    assert has_element?(view, "#grade-list article:first-child time[datetime='2026-09-17']")

    view |> element("#show-more-grades") |> render_click()
    assert has_element?(view, "#grade-list article:nth-child(10)")
    refute has_element?(view, "#grade-list article:nth-child(11)")

    view |> element("#show-more-grades") |> render_click()
    assert has_element?(view, "#grade-list article:nth-child(12)")
    refute has_element?(view, "#show-more-grades")
    assert has_element?(view, "#overall-average", "14,50 / 20")

    view |> form("#grade-period-form", %{"period" => "semester2"}) |> render_change()
    render_async(view)
    assert has_element?(view, "#grade-list article:nth-child(5)")
    refute has_element?(view, "#grade-list article:nth-child(6)")
    view |> element("#show-more-grades") |> render_click()

    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert has_element?(view, "#grade-list article:nth-child(5)")
    refute has_element?(view, "#grade-list article:nth-child(6)")
    assert has_element?(view, "#show-more-grades")
    assert has_element?(view, "#grade-list", "Maths b")
    refute has_element?(view, "#grade-list", "Maths a")
  end

  test "notes show empty and failed states and can retry", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    Application.put_env(:captain_notes, :dashboard_test_mode, :empty)
    view |> element("#nav-notes") |> render_click()
    render_async(view)
    assert has_element?(view, "#no-grades")
    assert has_element?(view, "#no-averages")
    assert has_element?(view, "#overall-average", "Non disponible")
    Application.put_env(:captain_notes, :dashboard_test_mode, :grades_failure)
    view |> form("#grade-period-form", %{"period" => "semester2"}) |> render_change()
    render_async(view)
    assert has_element?(view, "#flash-error")
    refute has_element?(view, "#no-grades")
    Application.delete_env(:captain_notes, :dashboard_test_mode)
    view |> element("#retry-error") |> render_click()
    render_async(view)
    assert has_element?(view, "#grade-list", "Maths a")
  end

  test "direct notes URL restores page, week and period without duplicate reads", %{conn: conn} do
    url = "/alice/notes?week=2026-09-21&period=semester2"
    {:ok, view, _} = live(conn, url)
    render_async(view)
    assert has_element?(view, "#nav-notes[aria-current=page]")

    assert has_element?(
             view,
             "#dashboard-navigation #grade-period-picker input[value=semester2][checked]"
           )

    assert_receive {:grades, "a", "semester2"}
    refute_received {:grades, _, _}
    view |> element("#nav-cantine") |> render_click()
    assert_patch(view, "/alice/menu?week=2026-09-21&period=semester2")
    render_async(view)
    assert_receive {:menus, "a", ~D[2026-09-21], ~D[2026-09-27]}
    view |> element("#next-week") |> render_click()
    assert_patch(view, "/alice/menu?week=2026-09-28&period=semester2")
    render_async(view)
    view |> element("#nav-agenda") |> render_click()
    assert_patch(view, "/alice?week=2026-09-28&period=semester2")
    render_async(view)
    view |> element("#nav-notes") |> render_click()
    assert_patch(view, "/alice/notes?week=2026-09-28&period=semester2")
    render_async(view)
    render_patch(view, url)
    render_async(view)
    assert has_element?(view, "#nav-notes[aria-current=page]")
    view |> element("#nav-agenda") |> render_click()
    render_async(view)
    assert has_element?(view, "#week-label", "21/09")
    view |> element("#today-view") |> render_click()
    assert_patch(view, "/alice?period=semester2")
    render_async(view)
    {:ok, reopened, _} = live(conn, url)
    render_async(reopened)
    assert has_element?(reopened, "#grade-period-picker input[value=semester2][checked]")
  end

  test "grade simulation updates immediately and returns to averages in the same period", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice/notes?period=semester2")
    render_async(view)
    assert_receive {:grades, "a", "semester2"}
    view |> element("#grades-panel-averages") |> render_click()
    view |> element("#grade-simulation-link a", "Simuler une note") |> render_click()
    assert_patch(view, "/alice/notes/simulation?period=semester2")
    assert has_element?(view, "#grades-content[hidden]")

    assert has_element?(
             view,
             "#simulation-score[type=number][min='0'][max='20'][step='1'][value='15']"
           )

    assert has_element?(view, "#grade-simulation-form input[type=radio][value='1'][checked]")
    assert has_element?(view, "#simulated-subject-average .simulation-score", "14,75")
    assert has_element?(view, "#simulated-overall-average .simulation-delta", "+0,25")
    assert page_title(view) == "Alice - Notes - Simuler une note"

    view
    |> form("#grade-simulation-form", simulation: %{score: "20", coefficient: "2"})
    |> render_change()

    assert has_element?(view, "#simulated-subject-average .simulation-score", "18,17")
    assert has_element?(view, "#simulated-overall-average .simulation-delta", "+3,67")

    view
    |> form("#grade-simulation-form", simulation: %{score: "0", coefficient: "0.5"})
    |> render_change()

    assert has_element?(view, "#simulated-subject-average .simulation-delta", "-4,83")
    refute_received {:grades, _, _}

    view |> element("#simulation-breadcrumb a", "Retour aux notes") |> render_click()
    assert_patch(view, "/alice/notes?period=semester2")
    assert has_element?(view, "#grades-content[data-panel=averages]:not([hidden])")
    refute has_element?(view, "#grade-simulation")
    assert has_element?(view, "#overall-average", "14,50")
  end

  test "simulation step buttons recalculate averages and respect score limits", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/notes/simulation")
    render_async(view)
    view |> element("#simulation-increase") |> render_click()
    assert has_element?(view, "#simulation-score[value='16']")
    assert has_element?(view, "#simulated-subject-average .simulation-score", "15,25")
    view |> element("#simulation-decrease") |> render_click()
    assert has_element?(view, "#simulation-score[value='15']")

    for {score, button, boundary} <- [{"19", "increase", "20"}, {"1", "decrease", "0"}] do
      view |> form("#grade-simulation-form", simulation: %{score: score}) |> render_change()
      view |> element("#simulation-#{button}") |> render_click()
      assert has_element?(view, "#simulation-score[value='#{boundary}']")
      assert has_element?(view, "#simulation-#{button}[disabled]")
    end
  end

  test "simulation supports direct URLs, period changes and invalid form values", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/notes/simulation")
    render_async(view)

    assert has_element?(
             view,
             "#responsive-header[data-page-url='/alice/notes/simulation?period=semester1']"
           )

    assert has_element?(view, "#simulation-title", "Simuler une note")

    view |> form("#grade-simulation-form", simulation: %{score: ""}) |> render_change()
    assert has_element?(view, "#simulation-error", "entre 0 et 20")
    refute has_element?(view, "#simulated-subject-average")

    render_change(view, "simulate-grade", %{
      "simulation" => %{"subject" => "unknown", "score" => "21", "coefficient" => "3"}
    })

    refute has_element?(view, "#simulated-subject-average")

    view |> form("#grade-period-form", %{"period" => "semester2"}) |> render_change()
    assert_patch(view, "/alice/notes/simulation?period=semester2")
    render_async(view)
    assert has_element?(view, "#simulation-score[value='15']")
    assert has_element?(view, "#simulated-subject-average")
    assert has_element?(view, "#simulation-breadcrumb a[href='/alice/notes?period=semester2']")
  end

  test "simulation changes subject and handles unavailable data", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :subject_grades)
    {:ok, view, _} = live(conn, "/alice/notes/simulation?period=semester1")
    render_async(view)

    view
    |> form("#grade-simulation-form",
      simulation: %{subject: CaptainNotes.Pronote.Grades.subject_key("Maths a")}
    )
    |> render_change()

    assert has_element?(view, "#simulated-subject-average .simulation-score")

    view
    |> form("#grade-simulation-form",
      simulation: %{subject: CaptainNotes.Pronote.Grades.subject_key("Français")}
    )
    |> render_change()

    assert has_element?(view, "#simulated-subject-average .simulation-score", "14,75")

    Application.put_env(:captain_notes, :dashboard_test_mode, :subject_empty)
    {:ok, missing, _} = live(conn, "/alice/notes/simulation")
    render_async(missing)
    assert has_element?(missing, "#simulated-subject-average", "Données insuffisantes")

    Application.put_env(:captain_notes, :dashboard_test_mode, :empty)
    {:ok, empty, _} = live(conn, "/alice/notes/simulation")
    render_async(empty)
    assert has_element?(empty, "#simulation-empty")
    refute has_element?(empty, "#grade-simulation-form")
  end

  test "notes canonicalize default and invalid periods once", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/notes?period=unknown")
    render_async(view)

    assert has_element?(
             view,
             "#responsive-header[data-page-url='" <> "/alice/notes?period=semester1" <> "']"
           )

    render_async(view)
    assert_receive {:grades, "a", "unknown"}
    refute_received {:grades, _, _}
    view |> form("#grade-period-form", %{"period" => "semester2"}) |> render_change()
    assert_patch(view, "/alice/notes?period=semester2")
    render_async(view)
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    assert_patch(view, "/basile/notes?period=semester2")
    render_async(view)
    assert_receive {:grades, "b", "semester2"}
  end

  test "homework displays attachment links using the shared resource style", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)

    assert has_element?(
             view,
             "#homework-days .lesson-resources .lesson-resource-link[href='https://school.test/exercices.pdf'][target='_blank'][rel='noopener noreferrer']",
             "Exercices.pdf"
           )
  end

  test "homework is a separate page preserving dates and period across sections and children", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice/devoirs?week=2026-09-21&period=semester2")
    render_async(view)
    assert has_element?(view, "#nav-devoirs[aria-current=page]")
    assert has_element?(view, "#homework-content:not([hidden])")
    assert has_element?(view, "#agenda-content[hidden]")
    assert has_element?(view, "#homework-days", "Français a")
    refute has_element?(view, "#homework script")
    assert_receive {:homework, "a", ~D[2026-09-21], ~D[2026-09-27]}
    refute_received {:lessons, _, _, _}
    assert_receive {:homework, "a", ~D[2026-09-18], ~D[2026-09-19]}
    view |> element("#next-week") |> render_click()
    assert_patch(view, "/alice/devoirs?week=2026-09-28&period=semester2")
    render_async(view)
    assert_receive {:homework, "a", ~D[2026-09-28], ~D[2026-10-04]}
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    assert_patch(view, "/basile/devoirs?week=2026-09-28&period=semester2")
    render_async(view)
    assert has_element?(view, "#homework-days", "Français b")
    view |> element("#nav-agenda") |> render_click()
    assert_patch(view, "/basile?week=2026-09-28&period=semester2")
    render_async(view)
    assert has_element?(view, "#homework-content[hidden]")
    assert has_element?(view, "#agenda-content:not([hidden])")
    render_patch(view, "/basile/devoirs?week=2026-09-28&period=semester2")
    render_async(view)
    view |> element("#today-view") |> render_click()
    assert_patch(view, "/basile/devoirs?period=semester2")
    render_async(view)
    assert_receive {:homework, "b", ~D[2026-09-18], ~D[2026-09-24]}
    assert has_element?(view, "#homework-days h3", "Pour aujourd’hui")
  end

  test "browser title follows the child and current page", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    assert page_title(view) == "Alice - Devoirs"
    view |> element("#nav-notes") |> render_click()
    render_async(view)
    assert page_title(view) == "Alice - Notes"
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert page_title(view) == "Basile - Notes"
    view |> element("#nav-cantine") |> render_click()
    render_async(view)
    assert page_title(view) == "Basile - Menu"
    view |> element("#nav-agenda") |> render_click()
    render_async(view)
    assert page_title(view) == "Basile - Agenda"
  end

  test "child profile cannot navigate to another child or the parent mailbox" do
    Application.put_env(:captain_notes, :pronote_client, ChildAPI)
    Application.put_env(:captain_notes, :dashboard_test_mode, :messages)
    conn = build_conn() |> Plug.Test.init_test_session(CaptainNotes.Auth.session("child-1"))
    {:ok, view, _} = live(conn, "/basile")
    render_async(view)
    assert has_element?(view, "#responsive-header[data-page-url='" <> "/alice" <> "']")
    assert has_element?(view, "#child-name", "Alice")
    refute has_element?(view, "#child-picker", "Basile")
    refute has_element?(view, "#open-parent-messages")
    render_click(view, "select-child", %{"id" => "b"})
    assert has_element?(view, "#child-name", "Alice")
    render_patch(view, "/basile/parent-messages/thread-parent")
    render_async(view)
    assert_patch(view, "/alice")
    refute has_element?(view, "#messages-content")
    refute_received :parent_discussions
  end

  test "message lists reveal ten more conversations at a time and preserve detail access" do
    Application.put_env(:captain_notes, :dashboard_test_mode, :many_messages)
    conn = build_conn() |> Plug.Test.init_test_session(CaptainNotes.Auth.session("parent-1"))
    {:ok, view, _} = live(conn, "/alice/parent-messages")
    render_async(view)

    assert length(view |> render() |> Floki.parse_document!() |> Floki.find(".discussion-card")) ==
             10

    view |> element("#show-more-messages") |> render_click()

    assert length(view |> render() |> Floki.parse_document!() |> Floki.find(".discussion-card")) ==
             20

    view |> element("#show-more-messages") |> render_click()

    assert length(view |> render() |> Floki.parse_document!() |> Floki.find(".discussion-card")) ==
             25

    refute has_element?(view, "#show-more-messages")
    render_patch(view, "/alice/parent-messages/thread-parent-25")
    assert has_element?(view, "#discussion-body-thread-parent-25")
    refute has_element?(view, "#show-more-messages")
    view |> element("#messages-breadcrumb a") |> render_click()
    assert has_element?(view, "#discussion-thread-parent-25")

    {:ok, detail, _} = live(conn, "/alice/parent-messages/thread-parent-25")
    render_async(detail)
    assert has_element?(detail, "#discussion-body-thread-parent-25")
  end

  test "parents have a separate inbox with its own breadcrumb and unread status" do
    Application.put_env(:captain_notes, :dashboard_test_mode, :messages)
    conn = build_conn() |> Plug.Test.init_test_session(CaptainNotes.Auth.session("parent-1"))
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#open-parent-messages", "Messages Camille")
    assert has_element?(view, "#open-messages", "Messages Alice")
    assert has_element?(view, "#parent-messages-unread-count", "2")
    view |> element("#open-parent-messages") |> render_click()
    assert_patch(view, "/alice/parent-messages")
    render_async(view)
    assert has_element?(view, "#discussion-thread-parent")
    assert has_element?(view, "#messages-title", "Messages Camille")

    assert has_element?(
             view,
             "#new-message[href='/alice/parent-messages/new']",
             "Nouveau message"
           )

    refute has_element?(view, "#discussion-thread-a")
    view |> element("#discussion-thread-parent a") |> render_click()
    assert_patch(view, "/alice/parent-messages/thread-parent")

    assert has_element?(
             view,
             "#reply-message[href='/alice/parent-messages/thread-parent/reply']",
             "Répondre"
           )

    assert has_element?(view, "#messages-breadcrumb a", "Retour aux messages")
    view |> element(".communication-detail-header .discussion-status") |> render_click()
    render_async(view)
    assert_receive {:mark_parent_discussion, "thread-parent", true}
    refute_received {:mark_discussion, _, _, _}
    refute has_element?(view, "#parent-messages-unread-count")
    assert has_element?(view, "#messages-unread-count", "2")
    view |> element("#messages-breadcrumb a") |> render_click()
    assert_patch(view, "/alice/parent-messages")
    view |> element("#nav-agenda") |> render_click()
    assert_patch(view, "/alice")
    render_async(view)
    view |> element("#open-messages") |> render_click()
    render_async(view)
    assert has_element?(view, "#messages-title", "Messages Alice")
    refute has_element?(view, "#new-message")
    view |> element("#discussion-thread-a a") |> render_click()
    refute has_element?(view, "#reply-message")
    assert has_element?(view, "#messages-breadcrumb a", "Retour aux messages")
  end

  test "family cannot open a parent's inbox even with a forged URL", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/parent-messages/thread-parent")
    render_async(view)
    assert has_element?(view, "#responsive-header[data-page-url='" <> "/alice" <> "']")
    refute has_element?(view, "#open-parent-messages")
    refute has_element?(view, "#messages-content")
    refute_received :parent_discussions
  end

  test "information without acknowledgement can be marked read and unread", %{conn: conn} do
    Application.put_env(
      :captain_notes,
      :dashboard_test_mode,
      :information_without_acknowledgement
    )

    {:ok, view, _} = live(conn, "/alice/messages/information-a")
    render_async(view)
    render_async(view)
    refute_received {:mark_discussion, _, _, _}
    assert has_element?(view, ".discussion-status[aria-label='Marquer comme lu']:not([disabled])")
    view |> element(".communication-detail-header .discussion-status") |> render_click()
    render_async(view)
    assert_receive {:mark_discussion, "a", "information-a", true}

    assert has_element?(
             view,
             ".discussion-status[aria-label='Marquer comme non lu']:not([disabled])",
             "Lu"
           )

    view |> element(".communication-detail-header .discussion-status") |> render_click()
    render_async(view)
    assert_receive {:mark_discussion, "a", "information-a", false}
    assert has_element?(view, ".discussion-status[aria-pressed=false]", "Non lu")
  end

  test "information button acknowledges explicitly and cannot undo confirmation", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :communications)
    {:ok, view, _} = live(conn, "/alice/messages/information-a")
    render_async(view)
    render_async(view)
    refute_received {:mark_discussion, _, _, _}
    assert has_element?(view, ".discussion-status[aria-pressed=false]", "Non lu")
    view |> element(".communication-detail-header .discussion-status") |> render_click()
    render_async(view)
    assert_receive {:mark_discussion, "a", "information-a", true}

    assert has_element?(
             view,
             ".discussion-status[disabled][aria-pressed=true]",
             "Lu"
           )

    render_click(view, "mark-discussion", %{"id" => "information-a"})
    refute_received {:mark_discussion, _, _, _}
  end

  test "all communication categories share the inbox and open separately", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :communications)
    {:ok, view, _} = live(conn, "/alice/messages")
    render_async(view)
    render_async(view)

    assert has_element?(
             view,
             ".communication-heading .communication-badge[data-kind=discussion][aria-label=Discussion] svg"
           )

    assert has_element?(
             view,
             ".communication-heading .communication-badge[data-kind=information][aria-label=Informations] svg"
           )

    assert has_element?(
             view,
             ".communication-heading .communication-badge[data-kind=survey][aria-label=Sondage] svg"
           )

    assert has_element?(view, "#messages-unread-count", "3")

    for kind <- [:discussion, :information, :survey] do
      assert has_element?(
               view,
               "#discussion-#{kind}-a .discussion-meta",
               "mercredi 09/09 à 11h22"
             )
    end

    view |> element("#discussion-survey-a .discussion-summary") |> render_click()
    assert has_element?(view, ".communication-detail-header", "Sujet survey")
    assert has_element?(view, "#discussion-body-survey-a", "Contenu survey")

    assert has_element?(
             view,
             "#discussion-body-survey-a .discussion-meta",
             "mercredi 09/09 à 11h22"
           )

    assert has_element?(
             view,
             ".lesson-resource-link[href='https://school.test/file.pdf']",
             "Fichier"
           )

    refute has_element?(view, "#discussion-information-a")
    refute has_element?(view, ".discussion-summary")
    assert has_element?(view, ".communication-detail-header .discussion-status", "Non lu")
  end

  test "an absence-only correspondence book displays an overview and full absence details", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :carnet_absences)
    {:ok, view, _} = live(conn, "/alice/carnet")
    render_async(view)
    refute has_element?(view, "#no-messages")
    assert has_element?(view, ".discussion-summary", "Absence aux cours")
    assert has_element?(view, ".discussion-actions .justification-badge", "Justifiée")
    assert has_element?(view, ".correspondence-summary", "Le 28 sept. de 8h10 à 11h15")
    refute has_element?(view, ".discussion-summary", "Vie scolaire")
    refute has_element?(view, ".discussion-preview")
    view |> element(".discussion-summary") |> render_click()
    assert_patch(view, "/alice/carnet/carnet-13-absence")
    assert has_element?(view, ".communication-detail-header .justification-badge", "Justifiée")

    assert has_element?(
             view,
             ".discussion-text",
             "Le 28/09/2026 de 8h10 à 11h15 (3h00 de cours manqués)"
           )

    assert has_element?(view, ".discussion-text", "Motif : Rendez-vous")
    refute has_element?(view, ".discussion-text", "Absence justifiée")
  end

  test "correspondence dropdown reuses the message list and details for the selected child", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    view |> element("#open-correspondence") |> render_click()
    assert_patch(view, "/alice/carnet")
    render_async(view)
    assert_receive {:correspondence, "a"}
    assert has_element?(view, "#messages-title", "Carnet de correspondance")
    assert has_element?(view, "#report-absence[href='/alice/carnet/new']", "Signaler absence")
    assert has_element?(view, "#discussion-carnet-a-10")
    refute has_element?(view, "#discussion-carnet-a-11")
    refute has_element?(view, "#new-message")
    refute has_element?(view, "#messages-content [phx-click='mark-discussion']")
    view |> element("#show-more-messages") |> render_click()
    assert has_element?(view, "#discussion-carnet-a-12")
    view |> element("#discussion-carnet-a-1 a.discussion-summary") |> render_click()
    assert_patch(view, "/alice/carnet/carnet-a-1")
    assert has_element?(view, ".discussion-text", "Très bon travail de a.")
    refute has_element?(view, "#messages-content script")
    refute has_element?(view, "#reply-message")
    view |> element("#messages-breadcrumb a") |> render_click()
    assert_patch(view, "/alice/carnet")
    view |> element(".child-picker-option[data-child-id]") |> render_click()
    render_async(view)
    assert_patch(view, "/basile/carnet")
    assert has_element?(view, "#discussion-carnet-b-1")
    refute has_element?(view, "#discussion-carnet-a-1")
  end

  test "correspondence handles direct links, missing entries, empty results and errors", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice/carnet/carnet-a-1")
    render_async(view)
    assert has_element?(view, ".discussion-text", "Très bon travail")
    render_patch(view, "/alice/carnet/missing")

    assert has_element?(
             view,
             "#messages-content",
             "Cette entrée du carnet n’est plus disponible."
           )

    Application.put_env(:captain_notes, :dashboard_test_mode, :empty)
    {:ok, empty, _} = live(conn, "/alice/carnet")
    render_async(empty)
    assert has_element?(empty, "#no-messages", "Aucun contenu dans le carnet")

    Application.put_env(:captain_notes, :dashboard_test_mode, :carnet_failure)
    {:ok, failed, _} = live(conn, "/alice/carnet")
    render_async(failed)
    refute has_element?(failed, "#no-messages")
    assert has_element?(failed, "#flash-error")
  end

  test "messages are reached from dropdown with explicit read actions and badge updates", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :messages)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    render_async(view)
    assert has_element?(view, "#messages-avatar-dot")
    assert has_element?(view, "#messages-unread-count", "2")
    refute has_element?(view, "#section-navigation #open-messages")
    view |> element("#open-messages") |> render_click()
    assert_patch(view, "/alice/messages")
    render_async(view)
    render_async(view)
    refute has_element?(view, "#date-navigation")
    view |> element("#discussion-thread-a .discussion-summary") |> render_click()
    assert_patch(view, "/alice/messages/thread-a")
    assert has_element?(view, ".communication-detail-header", "Discussion a")
    refute has_element?(view, ".discussion-summary")
    assert has_element?(view, ".discussion-status", "Non lu")
    refute_received {:mark_discussion, _, _, _}
    refute has_element?(view, "#messages-content script")
    assert has_element?(view, "#discussion-body-thread-a:not([hidden])")
    refute has_element?(view, "#discussion-other-a")
    refute has_element?(view, "#messages-content", "Autre contenu")
    view |> element(".communication-detail-header .discussion-status") |> render_click()
    render_async(view)
    assert_receive {:mark_discussion, "a", "thread-a", true}
    refute has_element?(view, "#messages-avatar-dot")
    assert has_element?(view, ".discussion-status[aria-pressed=true]", "Lu")
    refute has_element?(view, "#messages-unread-count")
    view |> element(".communication-detail-header .discussion-status") |> render_click()
    render_async(view)
    assert_receive {:mark_discussion, "a", "thread-a", false}
    assert has_element?(view, "#messages-unread-count", "2")
    view |> element("#messages-breadcrumb a", "Retour aux messages") |> render_click()
    assert_patch(view, "/alice/messages")
    assert has_element?(view, ".discussion-summary")
    refute has_element?(view, "#discussion-body-thread-a")
    view |> element("#discussion-other-a .discussion-summary") |> render_click()
    assert_patch(view, "/alice/messages/other-a")
    assert has_element?(view, "#discussion-body-other-a", "Autre contenu")
    refute has_element?(view, "#discussion-thread-a")
    view |> element(".child-picker-option[data-child-id]") |> render_click()
    render_async(view)
    render_async(view)
    assert has_element?(view, "#discussion-thread-b")
    refute has_element?(view, "#discussion-thread-a")
    view |> element("#nav-agenda") |> render_click()
    render_async(view)
    refute has_element?(view, "#messages-content")
  end

  test "a discussion can be opened directly and missing discussions have a way back", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :messages)
    {:ok, view, _} = live(conn, "/alice/messages/thread-a")
    render_async(view)
    render_async(view)
    assert has_element?(view, "#discussion-body-thread-a")
    assert has_element?(view, ".communication-detail-header", "Discussion a")
    refute has_element?(view, ".discussion-summary")
    render_patch(view, "/alice/messages/missing")
    assert has_element?(view, "#messages-content", "Cette discussion n’est plus disponible.")
    view |> element("#messages-breadcrumb a") |> render_click()
    assert_patch(view, "/alice/messages")
    assert has_element?(view, "#discussion-thread-a .discussion-summary")
  end

  test "messages explain missing student credentials", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :no_student)
    {:ok, view, _} = live(conn, "/alice/messages")
    render_async(view)
    assert has_element?(view, "#messages-content", "identifiants du compte élève")
    refute has_element?(view, "#messages-avatar-dot")
  end

  test "mobile agenda panel selection keeps loaded content", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#agenda-content[data-panel=timetable]")
    view |> element("#agenda-panel-events") |> render_click()
    assert has_element?(view, "#agenda-panel-events[aria-pressed=true]")
    assert has_element?(view, "#agenda-content[data-panel=events]")
    assert has_element?(view, "#upcoming-events", "Réunion a")
    view |> element("#agenda-panel-timetable") |> render_click()
    assert has_element?(view, "#agenda-content[data-panel=timetable]")
    assert has_element?(view, "#lesson-days", "Maths a")
  end

  test "events show eight initially and reveal the rest on demand", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :many_events)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#upcoming-title", "Évènements")
    assert has_element?(view, "#upcoming-events article:nth-child(8)")
    refute has_element?(view, "#upcoming-events article:nth-child(9)")
    view |> element("#show-more-events") |> render_click()
    assert has_element?(view, "#upcoming-events article:nth-child(12)")
    refute has_element?(view, "#show-more-events")
    view |> element(".child-picker-option[data-child-id]") |> render_click()
    render_async(view)
    refute has_element?(view, "#upcoming-events article:nth-child(9)")
    assert has_element?(view, "#show-more-events")
  end

  test "reloads children once if their resource IDs changed during loading", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :rotating_children)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert_receive {:events, "a-1"}
    assert_receive {:events, "a-2"}
    refute_received {:events, _}
    refute has_element?(view, "#flash-error")
    assert has_element?(view, "#upcoming-events", "Réunion a-2")
    assert has_element?(view, "#lesson-days", "Maths a-2")
  end

  test "a persistently inaccessible child stays an error after one retry", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :inaccessible_child)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert_receive {:events, "a"}
    assert_receive {:events, "a"}
    refute_received {:events, _}
    assert has_element?(view, "#flash-error", "Cet enfant")
  end

  test "events load for agenda, homework and menus, independently of the selected week", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice?week=2026-09-21")
    render_async(view)
    assert has_element?(view, "#upcoming-events", "Réunion a")
    assert has_element?(view, "#upcoming-events", "05/10/2026")
    refute has_element?(view, "#upcoming-events script")
    assert_receive {:events, "a"}
    refute_received {:events, _}
    view |> element(".child-picker-option[data-child-id]:not([aria-current])") |> render_click()
    render_async(view)
    assert has_element?(view, "#upcoming-events", "Réunion b")
    refute has_element?(view, "#upcoming-events", "Réunion a")
    assert_receive {:events, "b"}
    view |> element("#nav-devoirs") |> render_click()
    render_async(view)
    assert_receive {:events, "b"}
    view |> element("#nav-cantine") |> render_click()
    render_async(view)
    assert_receive {:events, "b"}
    view |> element("#nav-notes") |> render_click()
    render_async(view)
    refute_received {:events, _}
  end

  test "upcoming event background follows today rather than the displayed week", %{conn: conn} do
    Application.put_env(:captain_notes, :today, fn -> ~D[2026-10-02] end)
    {:ok, view, _} = live(conn, "/alice?week=2026-09-21")
    render_async(view)
    assert has_element?(view, "#upcoming-events article[data-imminent=true]", "Réunion a")

    Application.put_env(:captain_notes, :today, fn -> ~D[2026-10-01] end)
    render_click(view, "refresh", %{})
    render_async(view)
    assert has_element?(view, "#upcoming-events article[data-imminent=false]", "Réunion a")
  end

  test "event errors and empty results do not hide lessons", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :events_failure)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#flash-error")
    assert has_element?(view, "#lesson-days", "Maths a")
    refute has_element?(view, "#no-events")
    Application.put_env(:captain_notes, :dashboard_test_mode, :empty)
    view |> element("#retry-error") |> render_click()
    render_async(view)
    assert has_element?(view, "#no-events")
    refute has_element?(view, "#flash-error")
  end

  test "lesson highlighting follows start and end times without refetching", %{conn: conn} do
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 07:59:59] end)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#lesson-days article[data-state=upcoming]")
    assert_receive {:lessons, "a", _, _}
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 08:00:00] end)
    send(view.pid, :update_lesson_clock)
    assert has_element?(view, "#lesson-days article[data-state=current]", "En cours")
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 09:00:00] end)
    send(view.pid, :update_lesson_clock)
    assert has_element?(view, "#lesson-days article[data-state=past]")
    refute has_element?(view, "#lesson-days", "En cours")
    refute_received {:lessons, _, _, _}
  end

  test "canceled lessons highlight the current time slot while keeping their status", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :canceled)
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 08:30:00] end)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#lesson-days article[data-state=current]", "Annulé")

    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 09:00:00] end)
    send(view.pid, :update_lesson_clock)
    refute has_element?(view, "#lesson-days article[data-state=current]")
    assert has_element?(view, "#lesson-days article[data-state=past]", "Annulé")
  end

  test "highlight moves from lesson to pause to lunch and back without refetching", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :pauses)
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 11:14:59] end)
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert_receive {:lessons, "a", _, _}
    assert has_element?(view, "#lesson-days article[data-state=current]")
    refute has_element?(view, ".agenda-pause[data-state=current]")

    for {time, label} <- [{~N[2026-09-18 11:15:00], "Pause"}, {~N[2026-09-18 12:10:00], "Repas"}] do
      Application.put_env(:captain_notes, :now, fn -> time end)
      send(view.pid, :update_lesson_clock)
      assert has_element?(view, ".agenda-pause[data-state=current]", label)
      assert has_element?(view, ".agenda-pause[data-state=current]", "En cours")

      assert length(
               view
               |> element("#lesson-days")
               |> render()
               |> Floki.parse_fragment!()
               |> Floki.find("[data-state=current]")
             ) == 1

      refute has_element?(view, "#lesson-days article[data-state=current]")
    end

    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 12:55:00] end)
    send(view.pid, :update_lesson_clock)
    refute has_element?(view, ".agenda-pause[data-state=current]")
    assert has_element?(view, "#lesson-days article[data-state=current]")
    refute_received {:lessons, _, _, _}
  end

  test "past lesson notes open separately and return to the same agenda", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :lesson_content)
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 12:00:00] end)
    {:ok, view, _} = live(conn, "/alice?week=2026-09-14")
    render_async(view)
    assert has_element?(view, "svg[aria-label='Contenu du cours']")
    assert has_element?(view, "svg[aria-label='Ressources du cours']")
    view |> element(".lesson-detail-link") |> render_click()
    assert has_element?(view, "#lesson-detail", "Comparer des fractions")

    assert view
           |> render()
           |> Floki.parse_document!()
           |> Floki.find(".lesson-content-text")
           |> Floki.text() == "Comparer des fractions"

    assert has_element?(view, "#lesson-detail h2", "Maths a")
    assert has_element?(view, "#agenda-content[hidden]")
    assert has_element?(view, "#lesson-detail a[href='https://example.org/exercice']")
    view |> element("#lesson-breadcrumb a", "Retour à l’agenda") |> render_click()
    refute has_element?(view, "#lesson-detail")
    assert has_element?(view, "#agenda-content:not([hidden])")
    assert has_element?(view, ".lesson-detail-link[href*='week=2026-09-14']")
  end

  test "future lessons do not expose content links", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :lesson_content)
    Application.put_env(:captain_notes, :now, fn -> ~N[2026-09-18 07:00:00] end)
    {:ok, view, _} = live(conn, "/alice?week=2026-09-21")
    render_async(view)
    refute has_element?(view, ".lesson-detail-link")
    refute has_element?(view, "svg[aria-label='Contenu du cours']")
  end

  test "a detail URL cannot show a lesson outside the selected agenda", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :lesson_content)
    {:ok, view, _} = live(conn, "/alice?week=2026-09-14&lesson=unknown")
    render_async(view)
    assert has_element?(view, "#lesson-detail-empty")
    refute has_element?(view, "#lesson-detail article")
  end

  defmodule ControlledSession do
    use GenServer

    def start_link({owner, children, name}),
      do: GenServer.start_link(__MODULE__, {owner, children}, name: name)

    def init(state), do: {:ok, state}
    def handle_call(:children, _from, {_, children} = state), do: {:reply, {:ok, children}, state}
    def handle_call({:homework, _, _, _}, _from, state), do: {:reply, {:ok, []}, state}

    def handle_call(operation, from, {owner, _} = state) do
      send(owner, {:pending_read, operation, from})
      {:noreply, state}
    end
  end

  test "cached timetable silently loads the missing cycle and updates without navigation", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :cycles)
    {:ok, children} = API.children()
    {:ok, lessons} = API.lessons("a", ~D[2026-09-14], ~D[2026-09-18])
    {:ok, other} = API.lessons("a", ~D[2026-09-21], ~D[2026-09-25])
    old = CaptainNotes.Pronote.Session.for_account("family")
    DynamicSupervisor.terminate_child(CaptainNotes.Pronote.Supervisor, old)

    name =
      {:via, Registry,
       {CaptainNotes.Pronote.Registry, {"family", CaptainNotes.Accounts.fingerprint("family")}}}

    server = start_supervised!({ControlledSession, {self(), children, name}})
    CaptainNotes.Pronote.ReadCache.remember(server, {:children}, children)

    CaptainNotes.Pronote.ReadCache.remember(
      server,
      {:lessons, "a", ~D[2026-09-14], ~D[2026-09-18]},
      lessons
    )

    Application.put_env(:captain_notes, :pronote_client, CaptainNotes.Pronote)
    {:ok, view, _} = live(conn, "/alice/timetable?week=2026-09-14")
    assert_receive {:pending_read, {:lessons, "a", ~D[2026-09-14], _}, current_from}
    assert has_element?(view, ".week-lesson", "Cours A")
    refute render(view) =~ "en cours d’actualisation"
    GenServer.reply(current_from, {:ok, lessons})

    assert_receive {:pending_read, {:lessons, "a", ~D[2026-09-21], _}, other_from}
    refute has_element?(view, "[data-inactive-cycle=B]")
    GenServer.reply(other_from, {:ok, other})
    render_async(view)

    assert has_element?(view, "[data-inactive-cycle=B]", "Cours B")
    assert has_element?(view, ".week-lesson:not(.week-lesson-inactive)", "Cours A")
    refute render(view) =~ "en cours d’actualisation"
  end

  test "cached agenda stays visible during refresh and survives a failed refresh", %{conn: conn} do
    {:ok, children} = API.children()
    {:ok, lessons} = API.lessons("a", ~D[2026-09-14], ~D[2026-09-20])
    old = CaptainNotes.Pronote.Session.for_account("family")
    DynamicSupervisor.terminate_child(CaptainNotes.Pronote.Supervisor, old)

    name =
      {:via, Registry,
       {CaptainNotes.Pronote.Registry, {"family", CaptainNotes.Accounts.fingerprint("family")}}}

    server = start_supervised!({ControlledSession, {self(), children, name}})
    CaptainNotes.Pronote.ReadCache.remember(server, {:children}, children)
    CaptainNotes.Pronote.ReadCache.remember(server, {:events, "a"}, [])

    CaptainNotes.Pronote.ReadCache.remember(
      server,
      {:lessons, "a", ~D[2026-09-14], ~D[2026-09-20]},
      lessons
    )

    CaptainNotes.Pronote.ReadCache.invalidate({:owner_reads, server})

    Application.put_env(:captain_notes, :pronote_client, CaptainNotes.Pronote)
    {:ok, view, _} = live(conn, "/alice?week=2026-09-14")
    assert_receive {:pending_read, {:events, "a"}, events_from}
    assert has_element?(view, "#page-content:not([hidden])", "Maths a")
    GenServer.reply(events_from, {:ok, []})
    assert_receive {:pending_read, {:lessons, "a", _, _}, lessons_from}
    updated = Enum.map(lessons, &%{&1 | subject: "Cours actualisé"})
    GenServer.reply(lessons_from, {:ok, updated})
    render_async(view)
    assert has_element?(view, "#page-content:not([hidden])", "Cours actualisé")

    CaptainNotes.Pronote.ReadCache.remember(
      server,
      {:lessons, "a", ~D[2026-09-14], ~D[2026-09-20]},
      updated
    )

    render_click(view, "refresh")
    assert_receive {:pending_read, {:events, "a"}, events_from}
    assert has_element?(view, "#page-content:not([hidden])", "Cours actualisé")
    GenServer.reply(events_from, {:error, CaptainNotes.Pronote.Error.new(:network)})
    assert_receive {:pending_read, {:lessons, "a", _, _}, lessons_from}
    GenServer.reply(lessons_from, {:error, CaptainNotes.Pronote.Error.new(:network)})
    render_async(view)
    assert has_element?(view, "#page-content:not([hidden])", "Cours actualisé")
    assert render(view) =~ "dernières données disponibles restent affichées"
  end

  for {path, profile, text} <- [
        {"/alice?week=2026-09-14", "family", "Maths a"},
        {"/alice/timetable?week=2026-09-14", "family", "Maths a"},
        {"/alice/devoirs?week=2026-09-14", "family", "Français a"},
        {"/alice/menu?week=2026-09-14", "family", "Gratin"},
        {"/alice/messages", "child-1", "Sujet discussion"},
        {"/alice/parent-messages", "parent-1", "Sujet discussion"},
        {"/alice/reglages", "family", "Réglages"}
      ] do
    test "cached #{path} renders without waiting for Pronote" do
      Application.put_env(:captain_notes, :dashboard_test_mode, :communications)
      {:ok, children} = API.children()
      server = CaptainNotes.Pronote.Session.for_account(unquote(profile))
      CaptainNotes.Pronote.ReadCache.remember(server, {:children}, children)

      for {operation, args} <- [
            {:lessons, ["a", ~D[2026-09-14], ~D[2026-09-20]]},
            {:homework, ["a", ~D[2026-09-14], ~D[2026-09-20]]},
            {:menus, ["a", ~D[2026-09-14], ~D[2026-09-20]]},
            {:events, ["a"]},
            {:discussions, ["a"]},
            {:parent_discussions, []}
          ] do
        {:ok, value} = apply(API, operation, args)
        CaptainNotes.Pronote.ReadCache.remember(server, List.to_tuple([operation | args]), value)
      end

      Application.put_env(:captain_notes, :pronote_client, CaptainNotes.Pronote)
      :sys.suspend(server)

      try do
        conn =
          build_conn() |> Plug.Test.init_test_session(CaptainNotes.Auth.session(unquote(profile)))

        html = conn |> get(unquote(path)) |> html_response(200)
        assert html =~ unquote(text)
        assert [_] = html |> Floki.parse_document!() |> Floki.find("#page-content:not([hidden])")
        refute html =~ "Chargement des messages…"
      after
        :sys.resume(server)
        CaptainNotes.Pronote.ReadCache.invalidate(server)
      end
    end
  end

  test "HTTP notes render from cache while the Pronote session is blocked", %{conn: conn} do
    {:ok, children} = API.children()
    {:ok, report} = API.grades("a", nil)
    report = Map.put(report, :average_history, [])
    server = CaptainNotes.Pronote.Session.for_account("family")
    period = CaptainNotes.Pronote.Grades.period_key(report.period)
    key = {server, {:display, {:grades, {"a", period}}}}
    generation = CaptainNotes.Pronote.ReadCache.generation(key)

    snapshot = %{
      children: children,
      child: hd(children),
      report: report,
      period: period,
      default?: true
    }

    CaptainNotes.Pronote.ReadCache.put(key, snapshot, :timer.hours(24), generation)
    Application.put_env(:captain_notes, :pronote_client, CaptainNotes.Pronote)
    :ok = :sys.suspend(server)

    try do
      html = conn |> get("/alice/notes") |> html_response(200)
      assert html =~ "Moyenne générale"
      assert html =~ "overall-average"

      assert [_] =
               html
               |> Floki.parse_document!()
               |> Floki.find("#page-content:not([hidden]) #overall-average")
    after
      :sys.resume(server)
      CaptainNotes.Pronote.ReadCache.invalidate(server)
    end
  end

  test "initial notes render without waiting for the homework badge", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :slow_homework)
    {:ok, view, html} = live(conn, "/alice/notes")
    assert html =~ "Moyenne générale"
    assert_receive {:homework_pending, task}
    assert has_element?(view, "#page-content:not([hidden]) #overall-average")
    send(task, :finish_homework)
    render_async(view)
    assert has_element?(view, "#homework-nav-badge", "1")
  end

  test "homework badge stays visible during navigation without leaking to another child", %{
    conn: conn
  } do
    {:ok, view, _} = live(conn, "/alice")
    render_async(view)
    assert has_element?(view, "#homework-nav-badge", "1")
    Application.put_env(:captain_notes, :dashboard_test_mode, :slow_homework)
    view |> element("#nav-notes") |> render_click()
    assert_receive {:homework_pending, task}
    assert has_element?(view, "#nav-devoirs:not([disabled]) #homework-nav-badge", "1")
    assert has_element?(view, "#page-content:not([hidden]) #overall-average")
    send(task, :finish_homework)
    render_async(view)
    assert has_element?(view, "#homework-nav-badge", "1")
    render_click(view, "select-child", %{"id" => "b"})
    assert_receive {:homework_pending, other_task}
    refute has_element?(view, "#homework-nav-badge")
    send(other_task, :finish_homework)
    render_async(view)
  end

  test "homework toggle checks and unchecks only the selected child's task", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    assert has_element?(view, "#homework-toggle-task[aria-pressed=false]")
    assert has_element?(view, "#homework-nav-badge", "1")
    view |> element("#homework-toggle-task") |> render_click()
    render_async(view)
    assert_receive {:write_homework, "a", "task", true}
    assert has_element?(view, "#homework-toggle-task[aria-pressed=true]")
    refute has_element?(view, "#homework-nav-badge")
    view |> element("#homework-toggle-task") |> render_click()
    render_async(view)
    assert_receive {:write_homework, "a", "task", false}
    assert has_element?(view, "#homework-nav-badge", "1")
    assert has_element?(view, "#homework-toggle-task[aria-pressed=false]")
    render_click(view, "toggle-homework", %{"id" => "unknown"})
    refute_received {:write_homework, _, _, _}
  end

  test "homework toggle restores the read context before writing", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    Application.put_env(:captain_notes, :dashboard_test_mode, :requires_homework_read)

    view |> element("#homework-toggle-task") |> render_click()
    render_async(view)

    assert_receive {:write_homework, "a", "task", true}
    assert has_element?(view, "#homework-toggle-task[aria-pressed=true]")
    refute has_element?(view, "#flash-error")
  end

  test "homework is revalidated before writing and missing tasks are not written", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    Application.put_env(:captain_notes, :dashboard_test_mode, :empty)

    view |> element("#homework-toggle-task") |> render_click()
    render_async(view)

    refute_received {:write_homework, _, _, _}
    assert has_element?(view, "#flash-error", "Rechargez les devoirs")
  end

  test "homework read failures prevent writing", %{conn: conn} do
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    Application.put_env(:captain_notes, :dashboard_test_mode, :partial_failure)

    view |> element("#homework-toggle-task") |> render_click()
    render_async(view)

    refute_received {:write_homework, _, _, _}
    assert has_element?(view, "#homework-toggle-task[aria-pressed=false]")
  end

  test "parent write refusal keeps the confirmed status", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :write_failure)
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    view |> element("#homework-toggle-task") |> render_click()
    render_async(view)
    assert has_element?(view, "#flash-error", "compte élève")
    assert has_element?(view, "#homework-toggle-task[aria-pressed=false][disabled]")
    Application.delete_env(:captain_notes, :dashboard_test_mode)
    view |> element("#retry-error") |> render_click()
    render_async(view)
    refute has_element?(view, "#flash-error")
    refute has_element?(view, "#homework-toggle-task[disabled]")
  end

  test "pending writes are not optimistic and cannot overwrite another child's page", %{
    conn: conn
  } do
    Application.put_env(:captain_notes, :dashboard_test_mode, :slow_write)
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    view |> element("#homework-toggle-task") |> render_click()
    assert_receive {:write_pending, writer}
    assert has_element?(view, "#homework-toggle-task[aria-pressed=false][disabled]")
    render_click(view, "toggle-homework", %{"id" => "task"})
    assert_receive {:write_homework, "a", "task", true}
    refute_received {:write_homework, _, _, _}
    render_patch(view, "/basile/devoirs")
    send(writer, :finish_write)
    render_async(view)
    assert has_element?(view, "#homework-days", "Français b")
    assert has_element?(view, "#homework-toggle-task[aria-pressed=false]")
  end

  test "homework is read only when student credentials are absent", %{conn: conn} do
    Application.put_env(:captain_notes, :dashboard_test_mode, :no_student)
    {:ok, view, _} = live(conn, "/alice/devoirs")
    render_async(view)
    refute has_element?(view, "#homework-toggle-task")
    render_click(view, "toggle-homework", %{"id" => "task"})
    refute_received {:write_homework, _, _, _}
  end
end
