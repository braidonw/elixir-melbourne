defmodule ElixirMelbourne.Events.Talk do
  use Ecto.Schema

  import Ecto.Changeset

  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.Speaker

  schema "talks" do
    field :title, :string
    field :abstract, :string
    field :length, Ecto.Enum, values: [:lightning, :full]
    field :video_url, :string
    field :slides_url, :string

    belongs_to :event, Event
    has_many :speakers, Speaker, on_replace: :delete, preload_order: [asc: :id]

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  A changeset for the fields a Co-host edits.

  `event_id` is never cast. A Talk needs at least one Speaker.
  """
  def co_host_changeset(talk, attrs) do
    talk
    |> cast(attrs, [:title, :abstract, :length])
    |> validate_required([:title, :abstract, :length])
    |> validate_length(:title, max: 120)
    |> validate_length(:abstract, max: 5000)
    |> cast_assoc(:speakers,
      sort_param: :speakers_sort,
      drop_param: :speakers_drop,
      required: true
    )
  end

  @doc """
  A changeset for the fields a Speaker or Co-host edits on an existing Talk.

  Only the title, abstract, video URL and slides link are cast.
  """
  def details_changeset(talk, attrs) do
    talk
    |> cast(attrs, [:title, :abstract, :video_url, :slides_url])
    |> update_change(:video_url, &trim_url/1)
    |> update_change(:slides_url, &trim_url/1)
    |> validate_required([:title, :abstract])
    |> validate_length(:title, max: 120)
    |> validate_length(:abstract, max: 5000)
    |> validate_length(:video_url, max: 500)
    |> validate_length(:slides_url, max: 500)
    |> validate_change(:video_url, &validate_youtube_url/2)
    |> validate_change(:slides_url, &validate_slides_url/2)
  end

  defp trim_url(nil), do: nil
  defp trim_url(url), do: String.trim(url)

  @youtube_hosts ~w(youtube.com www.youtube.com m.youtube.com youtu.be www.youtube-nocookie.com)

  @doc """
  The video ID in a YouTube link, or nil when the link is not an accepted YouTube link.

  Accepts https `watch`, `embed` and `live` links, and `youtu.be` short links. Shorts are not accepted.
  """
  @spec youtube_id(String.t() | nil) :: String.t() | nil
  def youtube_id(nil), do: nil

  def youtube_id(url) when is_binary(url) do
    if String.valid?(url), do: url |> String.trim() |> URI.new() |> parsed_youtube_id()
  end

  defp parsed_youtube_id({:ok, %URI{scheme: "https", host: host} = uri})
       when host in @youtube_hosts do
    uri |> candidate_id() |> valid_id()
  end

  defp parsed_youtube_id({:ok, %URI{}}), do: nil
  defp parsed_youtube_id({:error, _part}), do: nil

  defp candidate_id(%URI{host: "youtu.be", path: path}) do
    case segments(path) do
      [id] -> id
      _other -> nil
    end
  end

  defp candidate_id(%URI{path: path, query: query}) do
    case segments(path) do
      ["watch"] -> (query || "") |> URI.decode_query() |> Map.get("v")
      [kind, id] when kind in ["embed", "live"] -> id
      _other -> nil
    end
  end

  defp segments(nil), do: []
  defp segments(path), do: String.split(path, "/", trim: true)

  defp valid_id(id) when is_binary(id) do
    if Regex.match?(~r/\A[A-Za-z0-9_-]{11}\z/, id), do: id
  end

  defp valid_id(nil), do: nil

  defp validate_youtube_url(field, value) do
    if youtube_id(value), do: [], else: [{field, "must be a YouTube link"}]
  end

  @doc """
  The slides link when it is an https link with a host, or nil.
  """
  @spec slides_link(String.t() | nil) :: String.t() | nil
  def slides_link(nil), do: nil

  def slides_link(url) when is_binary(url) do
    if String.valid?(url) and
         match?(
           {:ok, %URI{scheme: "https", host: host}} when is_binary(host) and host != "",
           URI.new(url)
         ),
       do: url
  end

  defp validate_slides_url(field, value) do
    if slides_link(value), do: [], else: [{field, "must be an https link"}]
  end

  @doc """
  The options for a length select.
  """
  @spec length_options() :: [{String.t(), atom()}]
  def length_options do
    [{"Lightning (about 10 minutes)", :lightning}, {"Full (about 25 minutes)", :full}]
  end
end
