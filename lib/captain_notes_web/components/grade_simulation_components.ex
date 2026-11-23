defmodule CaptainNotesWeb.GradeSimulationComponents do
  use CaptainNotesWeb, :html

  attr :form, :any, required: true
  attr :subjects, :list, required: true
  attr :result, :any, required: true

  def simulator(assigns) do
    ~H"""
    <div class="mx-auto max-w-2xl space-y-6">
      <h2 id="simulation-title" class="text-xl font-semibold text-[var(--day-ink)]">
        Simuler une note
      </h2>
      <%= if @subjects == [] do %>
        <.empty_state
          id="simulation-empty"
          text="Aucune matière disponible pour cette période."
        />
      <% else %>
        <div class="card border border-base-300 bg-base-100">
          <.form
            for={@form}
            id="grade-simulation-form"
            phx-change="simulate-grade"
            phx-submit="simulate-grade"
            class="card-body gap-6 p-5 sm:p-6"
          >
            <div class="space-y-2">
              <label for="simulation-subject" class="block font-medium">Matière</label>
              <select
                id="simulation-subject"
                name={@form[:subject].name}
                class="select w-full simulation-input"
              >
                <option
                  :for={{label, value} <- @subjects}
                  value={value}
                  selected={@form[:subject].value == value}
                >
                  {label}
                </option>
              </select>
            </div>
            <fieldset>
              <legend class="mb-2 font-medium">Coefficient</legend>
              <div class="flex flex-wrap gap-x-6 gap-y-2">
                <label
                  :for={{label, value} <- [{"0,5", "0.5"}, {"1", "1"}, {"2", "2"}]}
                  class="flex min-h-11 cursor-pointer items-center gap-2"
                >
                  <input
                    type="radio"
                    name={@form[:coefficient].name}
                    value={value}
                    checked={@form[:coefficient].value == value}
                    class="radio radio-sm simulation-radio"
                  />
                  {label}
                </label>
              </div>
            </fieldset>
            <div class="space-y-2">
              <label for="simulation-score" class="block font-medium">Note sur 20</label>
              <div class="simulation-score-controls flex items-center gap-3">
                <button
                  id="simulation-decrease"
                  type="button"
                  phx-click="step-simulation-score"
                  phx-value-step="-1"
                  aria-label="Diminuer la note"
                  disabled={@form[:score].value == "0"}
                  class="btn themed-mini-button size-11 p-0 text-xl"
                >
                  −
                </button>
                <input
                  id="simulation-score"
                  type="number"
                  name={@form[:score].name}
                  value={@form[:score].value}
                  min="0"
                  max="20"
                  step="1"
                  required
                  aria-describedby="simulation-error"
                  class="input w-24 text-center simulation-input"
                />
                <button
                  id="simulation-increase"
                  type="button"
                  phx-click="step-simulation-score"
                  phx-value-step="1"
                  aria-label="Augmenter la note"
                  disabled={@form[:score].value == "20"}
                  class="btn themed-mini-button size-11 p-0 text-xl"
                >
                  +
                </button>
              </div>
              <p id="simulation-error" class="text-sm text-error" role="status">
                <span :if={@result == {:error, :invalid}}>
                  Choisis une matière, un coefficient et une note entière entre 0 et 20.
                </span>
              </p>
            </div>
          </.form>
        </div>
        <div id="simulation-results" aria-live="polite" aria-atomic="true">
          <div :if={match?({:ok, _}, @result)} class="grid gap-4 sm:grid-cols-2">
            <% {:ok, result} = @result %>
            <.simulated_average
              id="simulated-subject-average"
              title="Moyenne de la matière"
              result={result.subject}
            />
            <.simulated_average
              id="simulated-overall-average"
              title="Moyenne générale"
              result={result.overall}
            />
          </div>
        </div>
        <p class="text-sm leading-relaxed text-base-content/60">
          Estimation à partir des données disponibles, le résultat peut différer de PRONOTE.
        </p>
      <% end %>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :result, :map, required: true

  def simulated_average(assigns) do
    assigns =
      assign(
        assigns,
        :delta,
        if(is_number(assigns.result.delta), do: Float.round(assigns.result.delta, 2))
      )

    ~H"""
    <div id={@id} class="card border border-base-300 bg-base-100">
      <div class="card-body gap-3 p-5 sm:p-6">
        <h3 class="text-sm font-medium text-base-content/70">{@title}</h3>
        <%= if is_number(@result.score) do %>
          <div class="flex flex-wrap items-baseline gap-3">
            <p class="simulation-score whitespace-nowrap text-3xl font-semibold text-[var(--day-ink)]">
              {format(@result.score)}<span class="text-base font-normal"> / 20</span>
            </p>
            <span
              :if={is_number(@delta)}
              class={[
                "simulation-delta whitespace-nowrap text-sm font-semibold",
                @delta > 0 && "text-success",
                @delta < 0 && "text-error",
                @delta == 0 && "text-base-content/60"
              ]}
            >
              {if @delta > 0, do: "+"}{format(@delta)}
            </span>
          </div>
        <% else %>
          <p class="text-sm text-base-content/60">
            Données insuffisantes pour estimer cette moyenne.
          </p>
        <% end %>
        <p :if={is_number(@result.current)} class="text-xs text-base-content/60">
          Actuellement : {format(@result.current)} / 20
        </p>
      </div>
    </div>
    """
  end

  defp format(value) do
    value = if value == 0, do: 0.0, else: value * 1.0
    value |> :erlang.float_to_binary(decimals: 2) |> String.replace(".", ",")
  end
end
