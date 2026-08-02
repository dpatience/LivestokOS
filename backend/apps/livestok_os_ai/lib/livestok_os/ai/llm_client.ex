defmodule LivestokOs.AI.LLMClient do
  @moduledoc """
  HTTP client for chat and embedding APIs.

  Provider-agnostic via `LivestokOs.AI.LLMConfig`: set `LLM_API_KEY` and
  `LLM_API_BASE_URL` for any OpenAI-compatible endpoint, or `LLM_API_STYLE=anthropic`
  for Anthropic's Messages API (chat only).

  All calls run through `LivestokOs.AI.TaskSupervisor` with a 30-second timeout.

  ## Injectable for testing

      Application.get_env(:livestok_os_ai, :llm_client, LivestokOs.AI.LLMClient)
  """

  alias LivestokOs.AI.LLMConfig

  @timeout 30_000
  @anthropic_version "2023-06-01"

  @doc """
  Sends a chat completion request to the configured provider.

  ## Options
  - `:model` — model name (default from `LLMConfig.chat_model/0`)
  - `:temperature` — sampling temperature (default: `0.55`)
  - `:max_tokens` — max tokens in response (default: `2048`)
  - `:timeout` — request timeout in ms (default: `30_000`; use `120_000` for long research synthesis)
  """
  def chat_completion(messages, opts \\ []) do
    unless LLMConfig.configured?() do
      {:error, :llm_not_configured}
    else
      case LLMConfig.api_style() do
        "anthropic" -> anthropic_chat(messages, opts)
        _ -> openai_chat(messages, opts)
      end
    end
  end

  @doc """
  Sends a chat completion request with tool definitions (function calling).

  Works with both OpenAI function-calling and Anthropic tool-use wire formats,
  normalising to one shape:

      {:ok, %{content: text_or_nil, tool_calls: [%{id: id, name: name, arguments: map}]}}

  ## Message format (provider-neutral)

  - `%{role: "system" | "user" | "assistant", content: text}`
  - assistant turn that called tools:
    `%{role: "assistant", content: text_or_nil, tool_calls: [%{id:, name:, arguments: map}]}`
  - tool result turn:
    `%{role: "tool", tool_call_id: id, name: name, content: json_string}`

  ## Tool format

      %{name: "list_animals", description: "...", parameters: %{json schema}}
  """
  def chat_with_tools(messages, tools, opts \\ []) do
    cond do
      not LLMConfig.configured?() ->
        {:error, :llm_not_configured}

      LLMConfig.api_style() == "anthropic" ->
        anthropic_chat_with_tools(messages, tools, opts)

      true ->
        openai_chat_with_tools(messages, tools, opts)
    end
  end

  @doc """
  Generates an embedding vector for the given text.
  Returns `{:ok, [float]}` on success. Not available for Anthropic style.
  """
  def embed(text) do
    cond do
      not LLMConfig.configured?() ->
        {:error, :not_configured}

      LLMConfig.api_style() == "anthropic" ->
        {:error, :embeddings_not_supported}

      true ->
        body = %{
          model: LLMConfig.embed_model(),
          input: text
        }

        supervised_request(fn ->
          Req.post(
            "#{LLMConfig.base_url()}/embeddings",
            json: body,
            headers: openai_auth_headers(),
            receive_timeout: @timeout
          )
        end)
        |> handle_embed_response()
    end
  end

  defp openai_chat(messages, opts) do
    model = Keyword.get(opts, :model, LLMConfig.chat_model())
    temperature = Keyword.get(opts, :temperature, 0.55)
    max_tokens = Keyword.get(opts, :max_tokens, 2048)
    timeout = Keyword.get(opts, :timeout, @timeout)

    body = %{
      model: model,
      messages: normalize_openai_messages(messages),
      temperature: temperature,
      max_tokens: max_tokens
    }

    supervised_request(
      fn ->
        Req.post(
          "#{LLMConfig.base_url()}/chat/completions",
          json: body,
          headers: openai_auth_headers(),
          receive_timeout: timeout
        )
      end,
      timeout
    )
    |> handle_openai_chat_response()
  end

  # ── Tool calling: OpenAI ──────────────────────────────────────────────

  defp openai_chat_with_tools(messages, tools, opts) do
    model = Keyword.get(opts, :model, LLMConfig.chat_model())
    temperature = Keyword.get(opts, :temperature, 0.2)
    max_tokens = Keyword.get(opts, :max_tokens, 2048)

    body =
      %{
        model: model,
        messages: Enum.map(messages, &to_openai_message/1),
        temperature: temperature,
        max_tokens: max_tokens
      }
      |> maybe_put_tools(tools)

    supervised_request(fn ->
      Req.post(
        "#{LLMConfig.base_url()}/chat/completions",
        json: body,
        headers: openai_auth_headers(),
        receive_timeout: @timeout
      )
    end)
    |> handle_openai_tools_response()
  end

  defp maybe_put_tools(body, tools) when is_list(tools) and tools != [] do
    Map.put(body, :tools, Enum.map(tools, &openai_tool_spec/1))
  end

  defp maybe_put_tools(body, _tools), do: body

  defp openai_tool_spec(tool) do
    %{
      "type" => "function",
      "function" => %{
        "name" => msg_get(tool, :name),
        "description" => msg_get(tool, :description),
        "parameters" => msg_get(tool, :parameters)
      }
    }
  end

  defp to_openai_message(msg) do
    if msg_get(msg, :role) == "tool" do
      %{
        "role" => "tool",
        "tool_call_id" => msg_get(msg, :tool_call_id),
        "content" => msg_get(msg, :content) || ""
      }
    else
      to_openai_chat_message(msg)
    end
  end

  defp to_openai_chat_message(msg) do
    base = %{"role" => msg_get(msg, :role), "content" => msg_get(msg, :content)}

    case msg_get(msg, :tool_calls) do
      calls when is_list(calls) and calls != [] ->
        Map.put(
          base,
          "tool_calls",
          Enum.map(calls, fn call ->
            %{
              "id" => msg_get(call, :id),
              "type" => "function",
              "function" => %{
                "name" => msg_get(call, :name),
                "arguments" => Jason.encode!(msg_get(call, :arguments) || %{})
              }
            }
          end)
        )

      _ ->
        base
    end
  end

  defp handle_openai_tools_response({:ok, %Req.Response{status: 200, body: body}}) do
    message =
      body
      |> Map.get("choices", [])
      |> List.first(%{})
      |> Map.get("message", %{})

    tool_calls =
      message
      |> Map.get("tool_calls", [])
      |> List.wrap()
      |> Enum.map(fn call ->
        %{
          id: call["id"],
          name: get_in(call, ["function", "name"]),
          arguments: decode_arguments(get_in(call, ["function", "arguments"]))
        }
      end)

    {:ok, %{content: message["content"], tool_calls: tool_calls}}
  end

  defp handle_openai_tools_response({:ok, %Req.Response{status: status, body: body}}) do
    {:error, {:api_error, status, body}}
  end

  defp handle_openai_tools_response({:error, :timeout}), do: {:error, :llm_unavailable}
  defp handle_openai_tools_response({:error, reason}), do: {:error, {:llm_unavailable, reason}}

  defp decode_arguments(args) when is_map(args), do: args

  defp decode_arguments(args) when is_binary(args) do
    case Jason.decode(args) do
      {:ok, map} when is_map(map) -> map
      _ -> %{}
    end
  end

  defp decode_arguments(_), do: %{}

  # ── Tool calling: Anthropic ───────────────────────────────────────────

  defp anthropic_chat_with_tools(messages, tools, opts) do
    model = Keyword.get(opts, :model, LLMConfig.chat_model())
    max_tokens = Keyword.get(opts, :max_tokens, 2048)
    temperature = Keyword.get(opts, :temperature, 0.2)

    {system, chat_messages} = split_anthropic_tool_messages(messages)

    body =
      %{
        model: model,
        max_tokens: max_tokens,
        temperature: temperature,
        messages: chat_messages,
        tools:
          Enum.map(tools, fn tool ->
            %{
              "name" => msg_get(tool, :name),
              "description" => msg_get(tool, :description),
              "input_schema" => msg_get(tool, :parameters)
            }
          end)
      }
      |> maybe_put_system(system)

    supervised_request(fn ->
      Req.post(
        "#{LLMConfig.base_url()}/messages",
        json: body,
        headers: anthropic_auth_headers(),
        receive_timeout: @timeout
      )
    end)
    |> handle_anthropic_tools_response()
  end

  # Anthropic has no "tool" role: tool results become user messages with
  # tool_result blocks, and assistant tool calls become tool_use blocks.
  defp split_anthropic_tool_messages(messages) do
    {system_parts, chat} =
      Enum.split_with(messages, fn m -> msg_get(m, :role) == "system" end)

    system =
      system_parts
      |> Enum.map(&msg_get(&1, :content))
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n\n")

    chat_messages =
      chat
      |> Enum.chunk_by(fn m -> msg_get(m, :role) == "tool" end)
      |> Enum.flat_map(fn chunk ->
        if msg_get(hd(chunk), :role) == "tool" do
          [
            %{
              "role" => "user",
              "content" =>
                Enum.map(chunk, fn m ->
                  %{
                    "type" => "tool_result",
                    "tool_use_id" => msg_get(m, :tool_call_id),
                    "content" => msg_get(m, :content) || ""
                  }
                end)
            }
          ]
        else
          Enum.map(chunk, &to_anthropic_message/1)
        end
      end)

    {system, chat_messages}
  end

  defp to_anthropic_message(msg) do
    role = msg_get(msg, :role)
    content = msg_get(msg, :content)

    case msg_get(msg, :tool_calls) do
      calls when is_list(calls) and calls != [] ->
        text_blocks =
          if content in [nil, ""], do: [], else: [%{"type" => "text", "text" => content}]

        tool_blocks =
          Enum.map(calls, fn call ->
            %{
              "type" => "tool_use",
              "id" => msg_get(call, :id),
              "name" => msg_get(call, :name),
              "input" => msg_get(call, :arguments) || %{}
            }
          end)

        %{"role" => "assistant", "content" => text_blocks ++ tool_blocks}

      _ ->
        %{"role" => role, "content" => content}
    end
  end

  defp handle_anthropic_tools_response({:ok, %Req.Response{status: 200, body: body}}) do
    blocks = Map.get(body, "content", [])

    content =
      blocks
      |> Enum.filter(&(&1["type"] == "text"))
      |> Enum.map_join("\n", & &1["text"])
      |> case do
        "" -> nil
        text -> text
      end

    tool_calls =
      blocks
      |> Enum.filter(&(&1["type"] == "tool_use"))
      |> Enum.map(fn block ->
        %{id: block["id"], name: block["name"], arguments: block["input"] || %{}}
      end)

    {:ok, %{content: content, tool_calls: tool_calls}}
  end

  defp handle_anthropic_tools_response({:ok, %Req.Response{status: status, body: body}}) do
    {:error, {:api_error, status, body}}
  end

  defp handle_anthropic_tools_response({:error, :timeout}), do: {:error, :llm_unavailable}
  defp handle_anthropic_tools_response({:error, reason}), do: {:error, {:llm_unavailable, reason}}

  defp msg_get(map, key) when is_map(map) do
    Map.get(map, key) || Map.get(map, to_string(key))
  end

  defp anthropic_chat(messages, opts) do
    model = Keyword.get(opts, :model, LLMConfig.chat_model())
    max_tokens = Keyword.get(opts, :max_tokens, 2048)
    temperature = Keyword.get(opts, :temperature, 0.55)
    timeout = Keyword.get(opts, :timeout, @timeout)

    {system, chat_messages} = split_anthropic_messages(messages)

    body =
      %{
        model: model,
        max_tokens: max_tokens,
        temperature: temperature,
        messages: chat_messages
      }
      |> maybe_put_system(system)

    supervised_request(
      fn ->
        Req.post(
          "#{LLMConfig.base_url()}/messages",
          json: body,
          headers: anthropic_auth_headers(),
          receive_timeout: timeout
        )
      end,
      timeout
    )
    |> handle_anthropic_chat_response()
  end

  defp split_anthropic_messages(messages) do
    {system_parts, chat} =
      Enum.split_with(messages, fn m ->
        Map.get(m, "role") == "system" or Map.get(m, :role) == "system"
      end)

    system =
      system_parts
      |> Enum.map(fn m -> Map.get(m, "content") || Map.get(m, :content) end)
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n\n")

    chat_messages =
      Enum.flat_map(chat, fn m ->
        role = normalize_role(m)
        content = Map.get(m, "content") || Map.get(m, :content)

        case role do
          "user" -> [%{"role" => "user", "content" => content}]
          "assistant" -> [%{"role" => "assistant", "content" => content}]
          _ -> []
        end
      end)

    {system, chat_messages}
  end

  defp normalize_role(m) do
    (Map.get(m, "role") || Map.get(m, :role) || "user")
    |> to_string()
  end

  defp maybe_put_system(body, ""), do: body
  defp maybe_put_system(body, system), do: Map.put(body, :system, system)

  defp supervised_request(fun, timeout \\ @timeout) do
    task =
      Task.Supervisor.async_nolink(
        LivestokOs.AI.TaskSupervisor,
        fun,
        shutdown: timeout + 1_000
      )

    case Task.yield(task, timeout) || Task.shutdown(task) do
      {:ok, result} -> result
      nil -> {:error, :timeout}
      {:exit, reason} -> {:error, {:task_exit, reason}}
    end
  end

  defp handle_openai_chat_response({:ok, %Req.Response{status: 200, body: body}}) do
    content =
      body
      |> Map.get("choices", [])
      |> List.first(%{})
      |> get_in(["message", "content"])

    {:ok, content}
  end

  defp handle_openai_chat_response({:ok, %Req.Response{status: status, body: body}}) do
    {:error, {:api_error, status, body}}
  end

  defp handle_openai_chat_response({:error, :timeout}), do: {:error, :llm_unavailable}
  defp handle_openai_chat_response({:error, reason}), do: {:error, {:llm_unavailable, reason}}

  defp handle_anthropic_chat_response({:ok, %Req.Response{status: 200, body: body}}) do
    content =
      body
      |> Map.get("content", [])
      |> Enum.find_value("", fn
        %{"type" => "text", "text" => text} -> text
        _ -> nil
      end)

    {:ok, content}
  end

  defp handle_anthropic_chat_response({:ok, %Req.Response{status: status, body: body}}) do
    {:error, {:api_error, status, body}}
  end

  defp handle_anthropic_chat_response({:error, :timeout}), do: {:error, :llm_unavailable}
  defp handle_anthropic_chat_response({:error, reason}), do: {:error, {:llm_unavailable, reason}}

  defp handle_embed_response({:ok, %Req.Response{status: 200, body: body}}) do
    embedding =
      body
      |> Map.get("data", [])
      |> List.first(%{})
      |> Map.get("embedding")

    {:ok, embedding}
  end

  defp handle_embed_response({:ok, %Req.Response{status: status, body: body}}) do
    {:error, {:api_error, status, body}}
  end

  defp handle_embed_response({:error, :timeout}), do: {:error, :embedding_unavailable}
  defp handle_embed_response({:error, reason}), do: {:error, {:embedding_unavailable, reason}}

  defp openai_auth_headers do
    [
      {"authorization", "Bearer #{LLMConfig.api_key()}"},
      {"content-type", "application/json"}
    ]
  end

  defp normalize_openai_messages(messages) do
    Enum.map(messages, fn msg ->
      role =
        (msg_get(msg, :role) || "user")
        |> to_string()

      %{"role" => role, "content" => msg_get(msg, :content) || ""}
    end)
  end

  defp anthropic_auth_headers do
    [
      {"x-api-key", LLMConfig.api_key()},
      {"anthropic-version", @anthropic_version},
      {"content-type", "application/json"}
    ]
  end
end
