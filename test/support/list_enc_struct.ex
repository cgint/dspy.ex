defmodule ListEncStruct do
  @moduledoc false
  defstruct [:items]
end

defimpl Jason.Encoder, for: ListEncStruct do
  def encode(%{items: items}, opts), do: Jason.Encode.list(items, opts)
end
