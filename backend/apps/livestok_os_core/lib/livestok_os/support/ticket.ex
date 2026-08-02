defmodule LivestokOs.Support.Ticket do
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Inventory.Farm
  alias LivestokOs.Support.Message
  alias LivestokOs.User

  @statuses ~w(open pending resolved closed)
  @priorities ~w(low normal high urgent)

  schema "support_tickets" do
    field :public_number, :string
    field :subject, :string
    field :status, :string, default: "open"
    field :priority, :string, default: "normal"
    field :category, :string, default: "general"
    field :message_count, :integer, default: 0
    field :last_message_at, :utc_datetime
    field :first_response_at, :utc_datetime
    field :resolved_at, :utc_datetime

    belongs_to :farm, Farm
    belongs_to :created_by, User, foreign_key: :created_by_user_id
    belongs_to :assigned_to, User, foreign_key: :assigned_to_user_id
    has_many :messages, Message

    timestamps(type: :utc_datetime)
  end

  def changeset(ticket, attrs) do
    ticket
    |> cast(attrs, [
      :public_number,
      :farm_id,
      :created_by_user_id,
      :assigned_to_user_id,
      :subject,
      :status,
      :priority,
      :category,
      :message_count,
      :last_message_at,
      :first_response_at,
      :resolved_at
    ])
    |> validate_required([:public_number, :subject, :status, :priority])
    |> validate_inclusion(:status, @statuses)
    |> validate_inclusion(:priority, @priorities)
    |> unique_constraint(:public_number)
  end
end
