defmodule CaptainNotes.GradeSimulationTest do
  use ExUnit.Case, async: true
  alias CaptainNotes.GradeSimulation
  alias CaptainNotes.Pronote.Grades

  defp grade(id, score, out_of, coefficient, options \\ []) do
    Map.merge(
      %{
        id: id,
        subject: "Maths",
        score: score,
        out_of: out_of,
        coefficient: coefficient,
        bonus: false,
        optional: false
      },
      Map.new(options)
    )
  end

  defp report(grades) do
    %{
      grades: grades,
      averages: [
        %{id: "maths", subject: "Maths", score: "14,5", out_of: "20"},
        %{id: "fr", subject: "Français", score: "16", out_of: "20"},
        %{id: "en", subject: "Anglais", score: nil, out_of: "20"}
      ],
      overall: "15,25",
      overall_out_of: "20"
    }
  end

  defp params(score \\ "15", coefficient \\ "1", subject \\ "Maths") do
    %{"subject" => Grades.subject_key(subject), "score" => score, "coefficient" => coefficient}
  end

  test "weights all current marks once and anchors changes to published averages" do
    grades = [
      grade("1", "5,5", "10", "1"),
      grade("2", "8,5", "10", "0,5"),
      grade("3", "13", "20", "0.5"),
      grade("4", "17,5", "20", "1")
    ]

    report = report(grades ++ [hd(grades)])

    assert {:ok, result} = GradeSimulation.simulate(report, params("18"))
    assert_in_delta result.subject.score, 15.375, 0.00001
    assert_in_delta result.subject.delta, 0.875, 0.00001
    assert_in_delta result.overall.score, 15.6875, 0.00001
    assert_in_delta result.overall.delta, 0.4375, 0.00001

    assert {:ok, half} = GradeSimulation.simulate(report, params("18", "0.5"))
    assert_in_delta half.subject.score, 15, 0.00001
    assert {:ok, double} = GradeSimulation.simulate(report, params("18", "2"))
    assert_in_delta double.subject.score, 15.9, 0.00001
  end

  test "ignores ungraded, zero-weight, bonus and optional marks but counts zero penalties" do
    report =
      report([
        grade("1", "Absent", "20", "20"),
        grade("2", "Non noté", "20", "20"),
        grade("3", "20", "20", "20", bonus: true),
        grade("4", "20", "20", "20", optional: true),
        grade("5", "0", "20", "0"),
        grade("6", "0", "20", nil),
        grade("7", "Absent (zéro)", "20", "1"),
        grade("8", "Non rendu (zéro)", "20", "1"),
        grade("9", "10", "0", "10"),
        %{grade("other", "20", "20", "10") | subject: "Français"}
      ])

    assert {:ok, result} = GradeSimulation.simulate(report, params("0"))
    assert result.subject.score == 10.875
    assert result.subject.delta == -3.625
  end

  test "accepts boundary marks and rejects invalid or forged inputs" do
    report = report([grade("1", "14,5", "20", "1")])

    for score <- ["0", "20"],
        do: assert(match?({:ok, _}, GradeSimulation.simulate(report, params(score))))

    for score <- ["", "-1", "21", "15.5", "15x", "NaN", nil, %{}] do
      assert GradeSimulation.simulate(report, params(score)) == {:error, :invalid}
    end

    for coefficient <- ["0", "-1", "3", "1x", nil] do
      assert GradeSimulation.simulate(report, params("15", coefficient)) == {:error, :invalid}
    end

    assert GradeSimulation.simulate(report, params("15", "1", "Inconnue")) == {:error, :invalid}
    assert GradeSimulation.simulate(report, %{}) == {:error, :invalid}
  end

  test "a first mark adds a previously ungraded subject to the overall estimate" do
    assert {:ok, result} = GradeSimulation.simulate(report([]), params("18", "1", "Anglais"))
    assert result.subject == %{current: nil, score: 18.0, delta: nil}
    assert_in_delta result.overall.score, (15.25 * 2 + 18) / 3, 0.00001
  end

  test "missing data is not presented as an estimate" do
    assert {:ok, result} = GradeSimulation.simulate(report([]), params())
    assert result.subject.score == nil
    assert result.overall.score == nil

    report = %{report([grade("1", "14,5", "20", "1")]) | overall: nil}
    assert {:ok, result} = GradeSimulation.simulate(report, params())
    assert result.subject.score == 14.75
    assert result.overall.score == nil
  end

  test "normalizes published averages on another scale" do
    report = report([grade("1", "7,25", "10", "1")])
    [maths | rest] = report.averages

    report = %{
      report
      | averages: [%{maths | score: "7,25", out_of: "10"} | rest],
        overall: "7,625",
        overall_out_of: "10"
    }

    assert {:ok, result} = GradeSimulation.simulate(report, params())
    assert result.subject.score == 14.75
    assert result.overall.score == 15.375
  end
end
