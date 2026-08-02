defmodule LivestokOs.Gateways do
  @moduledoc """
  LoRaWAN gateway registry and authentication.

  Gateways forwarding telemetry over the public HTTP ingest endpoint must
  present a per-gateway bearer token. Only the SHA-256 hash of the token is
  stored; the plaintext is returned exactly once at issuance.

  The MQTT/ChirpStack path is trusted at the broker layer and is not gated
  here.
  """

  import Ecto.Query, warn: false

  alias LivestokOs.Repo
  alias LivestokOs.Infrastructure.LoraGateway

  @token_bytes 32

  @doc """
  Provisions a gateway for a farm and issues its first auth token.

  Returns `{:ok, gateway, plaintext_token}` — surface the token to the
  operator immediately; it cannot be recovered later.
  """
  def provision(attrs) do
    with {:ok, gateway} <-
           %LoraGateway{} |> LoraGateway.changeset(attrs) |> Repo.insert() do
      rotate_token(gateway)
    end
  end

  @doc "Issues a new token for an existing gateway (invalidates the old one)."
  def rotate_token(%LoraGateway{} = gateway) do
    token = generate_token()

    with {:ok, gateway} <-
           gateway |> LoraGateway.token_changeset(hash(token)) |> Repo.update() do
      {:ok, gateway, token}
    end
  end

  @doc """
  Authenticates an HTTP ingest request.

  Returns `{:ok, gateway}` when the EUI is known and the token matches (via
  constant-time comparison). Gateways provisioned before tokens existed have
  `auth_token_hash == nil` and are rejected with `:token_not_set` so they can
  be surfaced and migrated rather than silently trusted.
  """
  def authenticate(nil, _token), do: {:error, :missing_gateway_eui}

  def authenticate(_gateway_eui, token) when token in [nil, ""],
    do: {:error, :missing_token}

  def authenticate(gateway_eui, token) do
    case Repo.get_by(LoraGateway, gateway_eui: gateway_eui) do
      nil ->
        # Run a dummy comparison so a missing gateway and a wrong token take
        # the same time (no EUI enumeration via timing).
        Plug.Crypto.secure_compare(hash(token), hash("decoy"))
        {:error, :unknown_gateway}

      %LoraGateway{auth_token_hash: nil} ->
        {:error, :token_not_set}

      %LoraGateway{auth_token_hash: expected} = gateway ->
        if Plug.Crypto.secure_compare(hash(token), expected) do
          {:ok, gateway}
        else
          {:error, :invalid_token}
        end
    end
  end

  defp generate_token do
    :crypto.strong_rand_bytes(@token_bytes) |> Base.url_encode64(padding: false)
  end

  defp hash(token) do
    :crypto.hash(:sha256, token) |> Base.encode16(case: :lower)
  end
end
