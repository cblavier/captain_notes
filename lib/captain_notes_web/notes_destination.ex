defmodule CaptainNotesWeb.NotesDestination do
  @moduledoc false

  # Only accept supported notes and message destinations, never arbitrary redirects.
  def validate(value) when is_binary(value) and byte_size(value) <= 512 do
    with %URI{scheme: nil, host: nil, fragment: nil, path: path, query: query} <- URI.parse(value),
         %{
           "child" => child,
           "section" => section,
           "subject" => subject,
           "simulation" => simulation
         } <-
           Regex.named_captures(
             ~r"\A/(?<child>[\p{L}\p{N}_-]+)/(?<section>notes|messages|parent-messages)(?:/matiere/(?<subject>[A-Za-z0-9_-]{43})|/(?<simulation>simulation))?\z"u,
             URI.decode(path || "")
           ),
         true <- (subject == "" and simulation == "") or section == "notes" do
      params = URI.decode_query(query || "")
      period = params["period"]
      base = "/" <> URI.encode(child, &URI.char_unreserved?/1) <> "/" <> section
      base = if subject == "", do: base, else: base <> "/matiere/" <> subject
      base = if simulation == "", do: base, else: base <> "/simulation"

      if section == "notes" and is_binary(period) and
           Regex.match?(~r/\A[a-z0-9-]{1,80}\z/, period),
         do: base <> "?" <> URI.encode_query(%{"period" => period}),
         else: base
    else
      _ -> nil
    end
  rescue
    _ -> nil
  end

  def validate(_), do: nil

  def login_url(destination) do
    case validate(destination) do
      nil -> "/login"
      path -> "/login?" <> URI.encode_query(%{"return_to" => path})
    end
  end
end
