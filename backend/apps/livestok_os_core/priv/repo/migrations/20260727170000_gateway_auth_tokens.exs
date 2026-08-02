defmodule LivestokOs.Repo.Migrations.GatewayAuthTokens do
  @moduledoc """
  Phase 4 — authenticate LoRaWAN gateways.

  Adds a hashed auth token to `lora_gateways`. The plaintext token is shown
  once at provisioning; only the SHA-256 hash is stored. The HTTP ingest
  endpoint must present the token, closing the previous hole where knowing
  (or guessing) a gateway EUI was enough to inject telemetry.
  """
  use Ecto.Migration

  def change do
    alter table(:lora_gateways) do
      add :auth_token_hash, :string
      add :token_issued_at, :utc_datetime
    end
  end
end
