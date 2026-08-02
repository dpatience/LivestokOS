defmodule LivestokOs.Operations.DiaryEntry do
  @moduledoc """
  Farmer field diary note — handling, health, feed, reproduction, fence, or general.

  Synced from the farm PWA; appears in Consult case history and Livestock AI read tools.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Inventory.{Cow, Farm}
  alias LivestokOs.User

  @categories ~w(handling health feed repro fence note)

  schema "diary_entries" do
    field :category, :string
    field :note, :string
    field :recorded_at, :utc_datetime
    field :client_id, :string

    belongs_to :cow, Cow
    belongs_to :farm, Farm
    belongs_to :user, User

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(entry, attrs) do
    entry
    |> cast(attrs, [:category, :note, :recorded_at, :client_id, :cow_id, :farm_id, :user_id])
    |> validate_required([:category, :note, :recorded_at, :farm_id])
    |> validate_inclusion(:category, @categories)
    |> validate_length(:note, min: 1, max: 4000)
    |> unique_constraint([:farm_id, :client_id], name: :diary_entries_farm_client_id_index)
    |> assoc_constraint(:cow)
    |> assoc_constraint(:farm)
    |> assoc_constraint(:user)
  end

  def categories, do: @categories

  def normalize_category("Handling"), do: "handling"
  def normalize_category("Health"), do: "health"
  def normalize_category("Feed"), do: "feed"
  def normalize_category("Repro"), do: "repro"
  def normalize_category("Fence"), do: "fence"
  def normalize_category("Note"), do: "note"
  def normalize_category(cat) when is_binary(cat), do: String.downcase(cat)

  def display_category("handling"), do: "Handling"
  def display_category("health"), do: "Health"
  def display_category("feed"), do: "Feed"
  def display_category("repro"), do: "Repro"
  def display_category("fence"), do: "Fence"
  def display_category("note"), do: "Note"
  def display_category(cat) when is_binary(cat), do: String.capitalize(cat)
end
