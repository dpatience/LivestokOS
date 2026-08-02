defmodule LivestokOsWeb.AdminResearchController do
  use LivestokOsWeb, :controller

  alias LivestokOs.AI.{ResearchCorpus, ResearchIngestion}

  @doc "GET /api/admin/research/articles"
  def list_articles(conn, params) do
    with :ok <- require_admin(conn) do
      limit = parse_limit(params["limit"], 500)
      mode = params["mode"]
      trigger = params["trigger_reason"]

      articles =
        ResearchCorpus.list_articles(limit: limit)
        |> maybe_filter_mode(mode)
        |> maybe_filter_trigger(trigger)

      json(conn, %{data: articles})
    end
  end

  @doc "GET /api/admin/research/articles/:id"
  def show_article(conn, %{"id" => id}) do
    with :ok <- require_admin(conn) do
      json(conn, %{data: ResearchCorpus.get_article!(String.to_integer(id))})
    end
  end

  @doc "GET /api/admin/research/status"
  def status(conn, _params) do
    with :ok <- require_admin(conn) do
      json(conn, %{data: ResearchIngestion.status()})
    end
  end

  @doc "POST /api/admin/research/run_automatic"
  def run_automatic(conn, _params) do
    with :ok <- require_admin(conn) do
      case ResearchIngestion.trigger_automatic() do
        {:ok, job} ->
          json(conn, %{data: %{job_id: job.id, state: job.state, mode: "automatic"}})

        {:error, reason} ->
          conn |> put_status(:unprocessable_entity) |> json(%{error: inspect(reason)})
      end
    end
  end

  @doc "POST /api/admin/research/run_gap_scan"
  def run_gap_scan(conn, _params) do
    with :ok <- require_admin(conn) do
      case ResearchIngestion.trigger_gap_scan() do
        {:ok, job} ->
          json(conn, %{data: %{job_id: job.id, state: job.state, mode: "gap_scan"}})

        {:error, reason} ->
          conn |> put_status(:unprocessable_entity) |> json(%{error: inspect(reason)})
      end
    end
  end

  @doc "POST /api/admin/research/run_manual — enqueue AI paper for admin topic"
  def run_manual(conn, params) do
    with :ok <- require_admin(conn),
         topic when is_binary(topic) <- params["topic"] do
      farm_id = parse_optional_int(params["farm_id"])

      case ResearchIngestion.trigger_manual(topic, farm_id: farm_id) do
        {:ok, job} ->
          json(conn, %{
            data: %{
              job_id: job.id,
              state: job.state,
              mode: "manual",
              topic: String.trim(topic),
              farm_id: farm_id
            }
          })

        {:error, :topic_too_short} ->
          conn |> put_status(:bad_request) |> json(%{error: "topic must be at least 5 characters"})

        {:error, reason} ->
          conn |> put_status(:unprocessable_entity) |> json(%{error: inspect(reason)})
      end
    else
      _ ->
        conn |> put_status(:bad_request) |> json(%{error: "topic is required"})
    end
  end

  defp maybe_filter_mode(articles, mode) when mode in ["automatic", "manual"] do
    Enum.filter(articles, &(&1.ingestion_mode == mode))
  end

  defp maybe_filter_mode(articles, _), do: articles

  defp maybe_filter_trigger(articles, trigger)
       when trigger in ["automatic_scheduled", "automatic_gap", "manual"] do
    Enum.filter(articles, &(&1.trigger_reason == trigger))
  end

  defp maybe_filter_trigger(articles, _), do: articles

  defp require_admin(conn) do
    user = Guardian.Plug.current_resource(conn)

    if user.role == "super_admin" do
      :ok
    else
      conn
      |> put_status(:forbidden)
      |> json(%{error: "Super admin access required"})
      |> halt()
    end
  end

  defp parse_limit(nil, default), do: default

  defp parse_limit(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {n, _} when n > 0 -> min(n, 500)
      _ -> default
    end
  end

  defp parse_limit(value, _default) when is_integer(value) and value > 0, do: min(value, 500)
  defp parse_limit(_value, default), do: default

  defp parse_optional_int(nil), do: nil

  defp parse_optional_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp parse_optional_int(value) when is_integer(value), do: value
end
