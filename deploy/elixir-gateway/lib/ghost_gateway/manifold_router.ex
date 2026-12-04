defmodule GhostGateway.ManifoldRouter do
  @moduledoc """
  Distributed fanout & presence router powered by Discord's `manifold`.
  Groups subscriber PIDs by BEAM cluster node so cross-node broadcasts only
  serialize and traverse the Erlang distribution link once per target node.
  """
  use GenServer

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def register_user(uid, pid) do
    Registry.register(GhostGateway.UserRegistry, uid, pid)
    GenServer.cast(__MODULE__, {:presence, uid, :online})
  end

  def unregister_user(uid) do
    GenServer.cast(__MODULE__, {:presence, uid, :offline})
  end

  def join_room(room_id) do
    Registry.register(GhostGateway.RoomRegistry, room_id, :member)
  end

  def broadcast_room(room_id, payload) do
    pids =
      GhostGateway.RoomRegistry
      |> Registry.lookup(room_id)
      |> Enum.map(fn {pid, _val} -> pid end)

    if pids != [] do
      Manifold.send(pids, {:push_frame, payload})
    end

    length(pids)
  end

  def stats do
    GenServer.call(__MODULE__, :stats)
  end

  @impl true
  def init(_init_arg) do
    {:ok, %{online_users: MapSet.new(), messages_routed: 0}}
  end

  @impl true
  def handle_cast({:presence, uid, :online}, state) do
    {:noreply, %{state | online_users: MapSet.put(state.online_users, uid)}}
  end

  @impl true
  def handle_cast({:presence, uid, :offline}, state) do
    {:noreply, %{state | online_users: MapSet.delete(state.online_users, uid)}}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       online_users: MapSet.size(state.online_users),
       beam_processes: :erlang.system_info(:process_count),
       beam_memory_bytes: :erlang.memory(:total)
     }, state}
  end
end
