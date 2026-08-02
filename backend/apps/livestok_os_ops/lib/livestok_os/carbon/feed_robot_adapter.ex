defmodule LivestokOs.FeedRobot.Adapter do
  @moduledoc """
  Behaviour for feed-robot integration.

  Implementations are responsible for communicating with the physical
  feed-robot controller to trigger precision inhibitor dosing.

  # TODO: wire to vendor API — stub only
  """

  @doc """
  Triggers an inhibitor dose for a cow on the feed robot.

  `cow_id`  — the cow to dose.
  `params`  — map with at minimum `:inhibitor_type` and `:dose_mg`.

  Returns `:ok` on success or `{:error, reason}` on failure.
  """
  @callback trigger_dose(cow_id :: integer(), params :: map()) ::
              :ok | {:error, term()}
end

defmodule LivestokOs.FeedRobot.StubAdapter do
  @moduledoc """
  Default feed-robot adapter for development and CI.

  Logs the dose request and returns `:ok` without contacting hardware. Used
  wherever no real controller is configured.
  """
  @behaviour LivestokOs.FeedRobot.Adapter

  require Logger

  @impl true
  def trigger_dose(cow_id, params) do
    Logger.info("[FeedRobot.StubAdapter] trigger_dose cow=#{cow_id} params=#{inspect(params)}")

    :ok
  end
end

defmodule LivestokOs.FeedRobot.HTTPAdapter do
  @moduledoc """
  Feed-robot adapter that posts precision-dosing commands to a vendor HTTP
  controller.

  Most farm feed-robot controllers (DeLaval, Lely, GEA, and generic PLC
  gateways) expose a small REST surface on the farm LAN. This adapter targets
  the common shape:

      POST {base_url}/dose
      Authorization: Bearer {api_key}
      { "animal_id": <cow_id>, "inhibitor_type": "...", "dose_mg": <n> }

  Configure via application env (populated from env vars in `runtime.exs`):

      config :livestok_os_ops, :feed_robot,
        base_url: "http://feed-robot.local/api/v1",
        api_key: "...",
        dose_path: "/dose"          # optional override

  Any 2xx is success; other statuses and transport errors surface as
  `{:error, reason}` so `MethaneMitigation.trigger_inhibitor_dose/4` does not
  record a dose that never happened.
  """
  @behaviour LivestokOs.FeedRobot.Adapter

  require Logger

  @impl true
  def trigger_dose(cow_id, params) do
    config = config()

    cond do
      config[:base_url] in [nil, ""] ->
        {:error, :feed_robot_not_configured}

      true ->
        body = %{
          animal_id: cow_id,
          inhibitor_type: params[:inhibitor_type] || params["inhibitor_type"],
          dose_mg: params[:dose_mg] || params["dose_mg"]
        }

        url = String.trim_trailing(config[:base_url], "/") <> (config[:dose_path] || "/dose")

        case Req.post(url,
               json: body,
               headers: auth_headers(config),
               receive_timeout: 15_000,
               retry: false
             ) do
          {:ok, %Req.Response{status: status}} when status in 200..299 ->
            :ok

          {:ok, %Req.Response{status: status, body: resp}} ->
            Logger.warning(
              "[FeedRobot.HTTPAdapter] cow=#{cow_id} status=#{status} body=#{inspect(resp)}"
            )

            {:error, {:feed_robot_error, status}}

          {:error, reason} ->
            Logger.warning(
              "[FeedRobot.HTTPAdapter] cow=#{cow_id} request failed: #{inspect(reason)}"
            )

            {:error, {:feed_robot_request_failed, reason}}
        end
    end
  end

  defp auth_headers(config) do
    case config[:api_key] do
      key when is_binary(key) and key != "" -> [{"authorization", "Bearer #{key}"}]
      _ -> []
    end
  end

  defp config, do: Application.get_env(:livestok_os_ops, :feed_robot, [])
end
