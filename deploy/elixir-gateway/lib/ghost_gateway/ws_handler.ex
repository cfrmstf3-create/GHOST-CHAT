defmodule GhostGateway.WsHandler do
  @behaviour WebSock
  alias GhostGateway.{ErlpackCodec, ManifoldRouter}

  @impl true
  def init(opts) do
    uid = Map.get(opts, :uid, "anon")
    format = Map.get(opts, :format, :erlpack)
    ManifoldRouter.register_user(uid, self())
    {:ok, %{uid: uid, format: format}}
  end

  @impl true
  def handle_in({data, [opcode: opcode]}, state) do
    case ErlpackCodec.unpack(data) do
      {:ok, %{"type" => "subscribe", "roomId" => room_id}, fmt} ->
        ManifoldRouter.join_room(room_id)
        reply = %{"type" => "subscribed", "roomId" => room_id}
        {:push, encode_reply(reply, fmt), %{state | format: fmt}}

      {:ok, %{"type" => "broadcast", "roomId" => room_id} = frame, fmt} ->
        delivered = ManifoldRouter.broadcast_room(room_id, Map.put(frame, "senderUid", state.uid))
        reply = %{"type" => "ack", "roomId" => room_id, "delivered" => delivered}
        {:push, encode_reply(reply, fmt), %{state | format: fmt}}

      {:ok, %{"type" => "ping"}, fmt} ->
        {:push, encode_reply(%{"type" => "pong", "ts" => System.system_time(:millisecond)}, fmt),
         %{state | format: fmt}}

      _ ->
        err = %{"type" => "error", "code" => "invalid_frame", "opcode" => to_string(opcode)}
        {:push, encode_reply(err, state.format), state}
    end
  end

  @impl true
  def handle_info({:push_frame, payload}, state) do
    {:push, encode_reply(payload, state.format), state}
  end

  @impl true
  def terminate(_reason, state) do
    ManifoldRouter.unregister_user(state.uid)
    :ok
  end

  defp encode_reply(map, :erlpack), do: {:binary, ErlpackCodec.pack(map)}
  defp encode_reply(map, _json), do: {:text, Jason.encode!(map)}
end

defmodule GhostGateway.Router do
  use Plug.Router
  alias GhostGateway.ManifoldRouter

  plug :match
  plug :dispatch

  get "/health" do
    s = ManifoldRouter.stats()

    body =
      Jason.encode!(%{
        status: "ok",
        service: "ghost-elixir-gateway",
        vm: "BEAM",
        libraries: ["manifold", "erlpack"],
        online_users: s.online_users,
        beam_processes: s.beam_processes
      })

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, body)
  end

  get "/metrics" do
    s = ManifoldRouter.stats()

    prom = """
    # HELP ghost_elixir_online_users Active WebSocket users on Elixir BEAM gateway.
    # TYPE ghost_elixir_online_users gauge
    ghost_elixir_online_users #{s.online_users}
    # HELP ghost_elixir_beam_processes Active BEAM VM processes.
    # TYPE ghost_elixir_beam_processes gauge
    ghost_elixir_beam_processes #{s.beam_processes}
    # HELP ghost_elixir_beam_memory_bytes Total BEAM VM memory in bytes.
    # TYPE ghost_elixir_beam_memory_bytes gauge
    ghost_elixir_beam_memory_bytes #{s.beam_memory_bytes}
    """

    conn
    |> put_resp_content_type("text/plain; version=0.0.4; charset=utf-8")
    |> send_resp(200, prom)
  end

  get "/ws" do
    conn = fetch_query_params(conn)
    uid = Map.get(conn.query_params, "uid", "guest_#{:erlang.unique_integer([:positive])}")
    format = if Map.get(conn.query_params, "encoding") == "json", do: :json, else: :erlpack

    conn
    |> WebSockAdapter.upgrade(GhostGateway.WsHandler, %{uid: uid, format: format},
      timeout: 60_000
    )
    |> halt()
  end

  match _ do
    send_resp(conn, 404, "Not found")
  end
end
