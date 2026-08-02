defmodule LivestokOs.Support.Message do
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Support.Ticket
  alias LivestokOs.User

  schema "support_messages" do
    field :body, :string
    field :is_internal, :boolean, default: false

    belongs_to :ticket, Ticket
    belongs_to :author, User, foreign_key: :author_user_id

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(message, attrs) do
    message
    |> cast(attrs, [:ticket_id, :author_user_id, :body, :is_internal])
    |> validate_required([:ticket_id, :body])
    |> validate_length(:body, min: 1, max: 20_000)
  end
end
