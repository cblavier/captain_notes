defmodule CaptainNotes.GradeSimulation do
  @moduledoc "Estimates the effect of one extra mark without changing published grades."

  alias CaptainNotes.Pronote.{DisplayName, Grades}

  def subjects(nil), do: []

  def subjects(report) do
    report.averages
    |> Enum.uniq_by(& &1.subject)
    |> Enum.map(&{DisplayName.subject(&1.subject), Grades.subject_key(&1.subject)})
    |> Enum.sort_by(fn {label, _} ->
      label |> String.downcase() |> String.normalize(:nfd) |> String.replace(~r/\p{Mn}/u, "")
    end)
  end

  def defaults(options) do
    %{
      "subject" => options |> List.first({nil, ""}) |> elem(1),
      "coefficient" => "1",
      "score" => "15"
    }
  end

  def simulate(nil, _params), do: {:error, :unavailable}

  def simulate(report, params) do
    with average when not is_nil(average) <-
           Enum.find(report.averages, &(Grades.subject_key(&1.subject) == params["subject"])),
         coefficient when coefficient in [0.5, 1.0, 2.0] <- number(params["coefficient"]),
         score when is_number(score) and score >= 0 and score <= 20 and trunc(score) == score <-
           number(params["score"]) do
      current = normalized(average.score, average.out_of)
      grades = Enum.filter(report.grades, &(&1.subject == average.subject))
      weight = grades |> Enum.uniq_by(& &1.id) |> Enum.map(&grade_weight/1) |> Enum.sum()

      # Anchor the estimate to the published average. School-specific rounding,
      # bonus rules and subject weighting are not exposed by the current report.
      next =
        cond do
          is_number(current) and weight > 0 ->
            (current * weight + score * coefficient) / (weight + coefficient)

          is_nil(current) and grades == [] ->
            score

          true ->
            nil
        end

      overall = normalized(report.overall, report.overall_out_of)
      subject_count = Enum.count(report.averages, &is_number(normalized(&1.score, &1.out_of)))

      next_overall =
        cond do
          is_nil(next) or is_nil(overall) or subject_count == 0 -> nil
          is_number(current) -> overall + (next - current) / subject_count
          true -> (overall * subject_count + next) / (subject_count + 1)
        end

      {:ok, %{subject: result(current, next), overall: result(overall, next_overall)}}
    else
      _ -> {:error, :invalid}
    end
  end

  defp result(current, next) do
    %{
      current: current,
      score: next,
      delta: if(is_number(current) and is_number(next), do: next - current)
    }
  end

  defp grade_weight(grade) do
    score = if grade.score in ["Absent (zéro)", "Non rendu (zéro)"], do: "0", else: grade.score
    coefficient = number(grade.coefficient || "1")

    if is_number(normalized(score, grade.out_of)) and is_number(coefficient) and coefficient > 0 and
         !grade.bonus and !grade.optional,
       do: coefficient,
       else: 0
  end

  defp normalized(score, out_of) do
    with score when is_number(score) <- number(score),
         out_of when is_number(out_of) and out_of > 0 <- number(out_of || "20") do
      score * 20 / out_of
    else
      _ -> nil
    end
  end

  defp number(value) when is_binary(value) do
    case Float.parse(String.replace(value, ",", ".")) do
      {number, ""} -> number
      _ -> nil
    end
  end

  defp number(_), do: nil
end
