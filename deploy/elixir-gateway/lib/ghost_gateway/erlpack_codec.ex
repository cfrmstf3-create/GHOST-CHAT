defmodule GhostGateway.ErlpackCodec do
  @moduledoc """
  High-performance binary ETF serializer/deserializer compatible with Discord's
  `erlpack` library, Node.js `binaryFrameCodec.js`, and Flutter's `BinaryMessageCodec`.
  """

  @etf_version 131

  def pack(term) when is_map(term) do
    if Code.ensure_loaded?(:erlpack) and function_exported?(:erlpack, :pack, 1) do
      :erlpack.pack(term)
    else
      :erlang.term_to_binary(term)
    end
  end

  def unpack(<<@etf_version, _rest::binary>> = bin) do
    try do
      {:ok, :erlang.binary_to_term(bin, [:safe]), :erlpack}
    rescue
      _ -> {:error, :invalid_etf}
    end
  end

  def unpack(text) when is_binary(text) do
    case Jason.decode(text) do
      {:ok, map} when is_map(map) -> {:ok, map, :json}
      _ -> {:error, :invalid_json}
    end
  end
end
