defmodule CaptainNotesWeb.GradeComponents do
  use CaptainNotesWeb, :html
  import CaptainNotesWeb.ContentComponents

  attr :id, :string, default: "overall-average"
  attr :title, :string, default: "Moyenne générale"
  attr :score, :string, default: nil
  attr :class_score, :string, default: nil
  attr :out_of, :string, default: nil
  attr :points, :list, default: []
  attr :class_points, :list, default: []
  attr :chart_id, :string, default: "overall-trend"
  attr :chart_label, :string, default: "moyennes générales"
  attr :class_label, :string, default: "Moyenne générale de la classe"

  def average_summary(assigns) do
    ~H"""
    <div class="card min-w-0 border border-base-300 bg-base-100">
      <div class="card-body overall-summary gap-5 p-5 sm:p-6">
        <CaptainNotesWeb.GradeTrendChart.chart
          id={@chart_id}
          label={@chart_label}
          class_label={@class_label}
          points={@points}
          class_points={@class_points}
        />
        <div class="overall-summary-text space-y-3">
          <div class="flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <h3 class="text-lg font-medium text-neutral-700 dark:text-neutral-300">
              {@title}
            </h3>
            <p
              id={@id}
              class="whitespace-nowrap text-3xl font-semibold text-[var(--day-ink)]"
            >
              <% [score | scale] =
                String.split(mark(@score, @out_of, 2), " / ", parts: 2) %>
              {score}<span :for={out_of <- scale} class="text-lg font-medium"> / {out_of}</span>
            </p>
          </div>
          <p id={"class-#{@id}"} class="text-sm text-base-content/60">
            Moyenne de classe : {mark(@class_score, @out_of, 2)}
          </p>
        </div>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :grade, :map, required: true
  attr :subject_url, :string, default: nil

  def grade_card(assigns) do
    ~H"""
    <.content_card
      tag="article"
      id={@id}
      title_tag="h4"
      truncate_title
      data-new={to_string(CaptainNotes.GradeHistory.new?(@grade))}
    >
      <:title>
        <.link
          :if={@subject_url}
          patch={@subject_url}
          title={@grade.subject}
          class="rounded-sm hover:underline underline-offset-4 focus-visible:outline-2 focus-visible:outline-offset-2"
        >
          {@grade.subject}
        </.link>
        <span :if={!@subject_url} title={@grade.subject}>{@grade.subject}</span>
      </:title>
      <:title_badge :if={CaptainNotes.GradeHistory.new?(@grade)}>
        <span class="badge badge-sm normal-case border-0 bg-[var(--day-ink)] text-[var(--surface-background)]">
          Nouveau
        </span>
      </:title_badge>
      <:date>
        <time class="text-xs" datetime={Date.to_iso8601(@grade.date)}>
          {Calendar.strftime(@grade.date, "%d/%m/%Y")}
        </time>
      </:date>
      <div class="space-y-2 px-4 py-3">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <p class="text-xl font-semibold text-[var(--day-ink)]">
            {mark(@grade.score, @grade.out_of)}
          </p>
          <span :if={@grade.coefficient} class="text-xs text-base-content/60">
            Coefficient {@grade.coefficient}
          </span>
        </div>
        <p :if={@grade.comment && @grade.comment != ""}>
          {@grade.comment}
        </p>
        <div class="flex flex-wrap gap-x-5 gap-y-1 text-xs text-base-content/60">
          <span>Moy. classe : {@grade.average || "—"}</span><span>Min. : {@grade.min || "—"}</span><span>Max. : {@grade.max || "—"}</span>
          <span :if={@grade.bonus} class="badge badge-soft badge-xs">Bonus</span>
          <span :if={@grade.optional} class="badge badge-soft badge-xs">Facultatif</span>
        </div>
      </div>
    </.content_card>
    """
  end

  def mark(score, out_of, decimals \\ nil)

  def mark(nil, _out_of, _decimals), do: "Non disponible"

  def mark(score, out_of, decimals) do
    case Float.parse(String.replace(score, ",", ".")) do
      {number, ""} ->
        formatted =
          if decimals do
            number |> :erlang.float_to_binary(decimals: decimals) |> String.replace(".", ",")
          else
            score
          end

        if is_nil(out_of), do: formatted, else: "#{formatted} / #{out_of}"

      _ ->
        score
    end
  end
end
