defmodule Dspy.Signature.Adapters.JSONAdapter do
  @moduledoc """
  Signature adapter that only accepts a top-level JSON object.

  Unlike the default adapter, this adapter never attempts label parsing.

  Useful when you want "Return JSON only" semantics for untyped signatures.
  """

  @behaviour Dspy.Signature.Adapter

  @doc "The complete outer JSON Schema owned by JSONAdapter."
  def output_contract(%Dspy.Signature{} = signature) do
    contract_schema(signature, native?: true)
  end

  # The schema representation printed into prompt text. This preserves the
  # v0.4.10 zero-shot prompt bytes byte-for-byte: untyped :json fields keep the
  # property-less object schema (no "additionalProperties") while the native
  # :output_contract (native?: true) still declares them open.
  defp printed_contract(%Dspy.Signature{} = signature) do
    contract_schema(signature, native?: false)
  end

  defp contract_schema(signature, opts) do
    native? = Keyword.get(opts, :native?, true)
    fields = Enum.reject(signature.output_fields, &(&1.type == :tool_calls))

    %{
      "type" => "object",
      "properties" =>
        Map.new(fields, fn field ->
          {Atom.to_string(field.name), field_schema!(field, native?)}
        end),
      "required" => Enum.map(fields, &Atom.to_string(&1.name)),
      "additionalProperties" => true
    }
  end

  @impl true
  def format_instructions(%Dspy.Signature{} = signature, _opts \\ []) do
    contract = printed_contract(signature)
    schema_json = Jason.encode!(contract)
    example = contract |> minimal_example() |> Jason.encode!()

    "Return JSON only. Return one valid JSON object conforming to this complete output contract:\n#{schema_json}\nExample: #{example}\nDo not include any other text."
  end

  @impl true
  def format_request(%Dspy.Signature{} = signature, inputs, demos, opts \\ [])
      when is_map(inputs) and is_list(demos) do
    with {:ok, %{inputs: filtered_inputs, messages: history_messages}} <-
           Dspy.History.extract_messages(signature, inputs) do
      filtered_signature = %{
        signature
        | input_fields: Enum.reject(signature.input_fields, &(&1.type == :history))
      }

      prompt =
        Dspy.Signature.AdapterPipeline.legacy_prompt(
          filtered_signature,
          filtered_inputs,
          demos,
          __MODULE__,
          opts
        )

      request = %{messages: history_messages ++ [%{role: "user", content: prompt}]}

      if Enum.any?(signature.output_fields, &(&1.type == :tool_calls)) do
        request
      else
        Map.put(request, :output_contract, output_contract(signature))
      end
    end
  end

  @impl true
  def parse_outputs(%Dspy.Signature{} = signature, text, _opts \\ []) when is_binary(text) do
    with {:ok, decoded_map} <- Dspy.TypedOutputs.parse_json_object(text),
         {:ok, decoded_map} <- enforce_output_keyset(signature, decoded_map),
         {:ok, outputs} <- map_json_to_outputs(signature, decoded_map),
         :ok <- validate_output_structure(outputs, signature) do
      outputs
    else
      {:error, {:output_decode_failed, _reason}} = error ->
        error

      {:error, _reason} = error ->
        error
    end
  end

  defp field_schema!(%{schema: schema}, _native?) do
    case Dspy.TypedOutputs.native_schema(schema) do
      {:ok, native_schema} ->
        native_schema

      {:error, reason} ->
        raise ArgumentError, "cannot build native output schema: #{inspect(reason)}"
    end
  end

  defp field_schema!(field, native?) do
    schema = %{"type" => primitive_json_type(field.type)}

    schema =
      if is_list(Map.get(field, :one_of)), do: Map.put(schema, "enum", field.one_of), else: schema

    # Untyped :json fields are free-form objects. In the native contract they
    # must be declared open: providers enforcing the contract natively (Gemini
    # `responseJsonSchema`) otherwise treat a property-less object as `{}` and
    # drop every key (this silently emptied Dspy.ReAct `next_tool_args`).
    # The printed (v0.4.10-parity) schema keeps the property-less object.
    if native? and field.type == :json,
      do: Map.put(schema, "additionalProperties", true),
      else: schema
  end

  defp primitive_json_type(:integer), do: "integer"
  defp primitive_json_type(:number), do: "number"
  defp primitive_json_type(:boolean), do: "boolean"
  defp primitive_json_type(:json), do: "object"
  defp primitive_json_type(_), do: "string"

  defp minimal_example(%{"properties" => properties}) do
    Map.new(properties, fn {key, schema} -> {key, example_value(schema)} end)
  end

  defp example_value(%{"enum" => [value | _]}), do: value
  defp example_value(%{"type" => "object"}), do: %{}
  defp example_value(%{"type" => "array"}), do: []
  defp example_value(%{"type" => "integer"}), do: 0
  defp example_value(%{"type" => "number"}), do: 0
  defp example_value(%{"type" => "boolean"}), do: false
  defp example_value(_), do: ""

  # --- Adapter-owned few-shot demo rendering ---------------------------
  #
  # The JSON adapter owns the `Examples:` section for a few-shot request.
  # Each kept demo renders, in signature order:
  #   * one `FieldName: value` line per declared input field
  #     (binary values verbatim, structured values as canonical JSON), then
  #   * ONE compact deterministic JSON object envelope on the next line:
  #     `{"<output_field>": <json_value>, ...}` (no labels, no `inspect/1`).
  #
  # Demo completeness: a demo is skipped when any declared input field is
  # missing/nil or any declared (non-tool_calls) output field is absent.
  # Text outputs are selected with Dspy.Attrs.fetch/2 (atom keys win over
  # string keys); explicit nil is preserved as JSON `null`. Transport-level
  # `:tool_calls` outputs are excluded from envelopes entirely.

  @doc false
  def format_examples(%Dspy.Signature{} = signature, examples) when is_list(examples) do
    examples
    |> Enum.filter(fn example -> demo_complete?(signature, example) end)
    |> Enum.with_index(1)
    |> Enum.map(fn {example, idx} -> render_example(example, signature, idx) end)
    |> Enum.join("\n\n")
  end

  @doc false
  def format_live_section(%Dspy.Signature{} = signature) when is_list(signature.input_fields) do
    signature.input_fields
    |> Enum.map(fn field ->
      "#{String.capitalize(Atom.to_string(field.name))}: [input]"
    end)
    |> Enum.join("\n")
  end

  defp demo_complete?(signature, example) do
    inputs_complete? =
      Enum.all?(signature.input_fields, fn field ->
        case Dspy.Attrs.fetch(example, field.name) do
          {:ok, value} -> not is_nil(value)
          :error -> false
        end
      end)

    outputs_complete? =
      signature.output_fields
      |> Enum.reject(&(&1.type == :tool_calls))
      |> Enum.all?(fn field ->
        match?({:ok, _value}, Dspy.Attrs.fetch(example, field.name))
      end)

    inputs_complete? and outputs_complete?
  end

  defp render_example(example, signature, idx) do
    input_lines =
      Enum.map(signature.input_fields, fn field ->
        {:ok, value} = Dspy.Attrs.fetch(example, field.name)

        "#{String.capitalize(Atom.to_string(field.name))}: #{render_input_value(value)}"
      end)

    (["Example #{idx}:" | input_lines] ++ [envelope_for(example, signature)])
    |> Enum.join("\n")
  end

  # Binary values are written verbatim; everything else is canonical JSON.
  defp render_input_value(value) when is_binary(value), do: value

  defp render_input_value(value) do
    value |> canonical_json!() |> Jason.encode!()
  end

  defp envelope_for(example, signature) do
    pairs =
      signature.output_fields
      |> Enum.reject(&(&1.type == :tool_calls))
      |> Enum.map(fn field ->
        {:ok, value} = Dspy.Attrs.fetch(example, field.name)
        {Atom.to_string(field.name), canonical_json!(value)}
      end)

    pairs
    |> Enum.sort_by(fn {key, _value} -> key end)
    |> Jason.OrderedObject.new()
    |> Jason.encode!()
  end

  # Canonical, deterministic JSON for structured demo values:
  # * object keys are normalized to strings, sorted recursively and emitted as
  #   Jason.OrderedObject (stable across map-insertion orders),
  # * arrays keep their declared order,
  # * structs preserve module-defined Jason.Encoder implementations where
  #   available, with a recursive field-map fallback otherwise,
  # * atom/string key collisions after normalization are rejected with
  #   ArgumentError.
  defp canonical_json!(value)
       when is_binary(value) or is_number(value) or is_boolean(value) or is_nil(value),
       do: value

  defp canonical_json!(value) when is_atom(value), do: Atom.to_string(value)

  defp canonical_json!(value) when is_list(value), do: Enum.map(value, &canonical_json!/1)

  defp canonical_json!(%_{} = struct) do
    cond do
      # An ordered object built by callers: validate the pairs BEFORE any
      # map construction (Map.new would silently discard duplicate/colliding
      # entries), then re-canonicalize in place.
      is_struct(struct, Jason.OrderedObject) ->
        canonical_pairs!(struct.values)

      has_json_encoder?(struct) ->
        struct
        |> Jason.encode!()
        |> Jason.decode!()
        |> canonical_json!()

      true ->
        struct
        |> Map.from_struct()
        |> canonical_map!()
    end
  end

  defp canonical_json!(value) when is_map(value), do: canonical_map!(value)

  defp canonical_map!(map) when is_map(map) do
    canonical_pairs!(Enum.to_list(map))
  end

  defp canonical_pairs!(pairs) when is_list(pairs) do
    pairs =
      Enum.map(pairs, fn {key, value} ->
        {normalize_map_key!(key), canonical_json!(value)}
      end)

    pairs
    |> Enum.group_by(fn {key, _value} -> key end)
    |> Enum.each(fn {key, group} ->
      if length(group) > 1 do
        raise ArgumentError,
              "JSON demo encoding rejected colliding keys after normalization: " <>
                "#{inspect(key)} (#{inspect(Enum.map(group, fn {k, _v} -> k end))})"
      end
    end)

    pairs
    |> Enum.sort_by(fn {key, _value} -> key end)
    |> Jason.OrderedObject.new()
  end

  defp normalize_map_key!(key) when is_binary(key), do: key
  defp normalize_map_key!(key) when is_atom(key), do: Atom.to_string(key)
  defp normalize_map_key!(key) when is_integer(key), do: Integer.to_string(key)
  defp normalize_map_key!(key) when is_number(key), do: to_string(key)

  defp normalize_map_key!(key) do
    raise ArgumentError,
          "JSON demo encoding cannot serialize map keys of type: #{inspect(key)}"
  end

  defp has_json_encoder?(struct) do
    case Jason.Encoder.impl_for(struct) do
      Jason.Encoder.Any -> false
      nil -> false
      _impl -> true
    end
  end

  # JSONAdapter keyset contract: require all declared output keys; ignore extras.
  defp enforce_output_keyset(%Dspy.Signature{} = signature, decoded_map)
       when is_map(decoded_map) do
    expected_fields = Enum.map(signature.output_fields, & &1.name)
    expected_keys = Enum.map(expected_fields, &Atom.to_string/1)

    missing =
      expected_fields
      |> Enum.reject(fn field -> Map.has_key?(decoded_map, Atom.to_string(field)) end)

    case missing do
      [] ->
        {:ok, Map.take(decoded_map, expected_keys)}

      missing ->
        {:error, {:missing_required_outputs, missing}}
    end
  end

  defp map_json_to_outputs(signature, decoded_map) do
    signature.output_fields
    |> Enum.reduce_while({:ok, %{}}, fn field, {:ok, acc} ->
      key = Atom.to_string(field.name)
      value = Map.fetch!(decoded_map, key)

      case Map.get(field, :schema) do
        nil ->
          case validate_field_value(value, field) do
            {:ok, validated_value} ->
              {:cont, {:ok, Map.put(acc, field.name, validated_value)}}

            {:error, reason} ->
              {:halt, {:error, {:invalid_output_value, field.name, reason}}}
          end

        schema_spec ->
          case Dspy.TypedOutputs.validate_term(value, schema_spec) do
            {:ok, typed_value} ->
              {:cont, {:ok, Map.put(acc, field.name, typed_value)}}

            {:error, {:output_validation_failed, errors}} ->
              {:halt, {:error, {:output_validation_failed, %{field: field.name, errors: errors}}}}

            {:error, reason} ->
              {:halt, {:error, {:invalid_output_value, field.name, reason}}}
          end
      end
    end)
    |> case do
      {:ok, map} -> {:ok, map}
      {:error, _reason} = error -> error
    end
  end

  defp validate_field_value(value, field) do
    with {:ok, typed_value} <- validate_field_type(value, field.type),
         :ok <- validate_field_constraints(typed_value, field) do
      {:ok, typed_value}
    end
  end

  defp validate_field_constraints(value, field) do
    case Map.get(field, :one_of) do
      nil ->
        :ok

      allowed when is_list(allowed) ->
        case coerce_one_of_values(field, allowed) do
          {:ok, allowed} ->
            if value in allowed do
              :ok
            else
              {:error, {:not_in_allowed_set, allowed}}
            end

          {:error, reason} ->
            {:error, {:invalid_constraint, reason}}
        end

      other ->
        {:error, {:invalid_constraint, {:one_of, other}}}
    end
  end

  defp safe_stringify(raw) do
    cond do
      is_binary(raw) -> {:ok, raw}
      is_atom(raw) -> {:ok, Atom.to_string(raw)}
      is_number(raw) -> {:ok, to_string(raw)}
      true -> {:error, {:cannot_stringify, raw}}
    end
  end

  defp coerce_one_of_values(%{type: type}, allowed) do
    allowed
    |> Enum.reduce_while({:ok, []}, fn raw, {:ok, acc} ->
      case validate_field_type(raw, type) do
        {:ok, typed} ->
          {:cont, {:ok, [typed | acc]}}

        {:error, _reason} ->
          with {:ok, raw_str} <- safe_stringify(raw),
               {:ok, typed} <- validate_field_type(raw_str, type) do
            {:cont, {:ok, [typed | acc]}}
          else
            {:error, reason} -> {:halt, {:error, {:one_of_values_invalid, raw, reason}}}
          end
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      {:error, _reason} = error -> error
    end
  end

  defp validate_field_type(value, type) do
    case type do
      :string ->
        cond do
          is_binary(value) -> {:ok, value}
          is_atom(value) -> {:ok, Atom.to_string(value)}
          is_number(value) -> {:ok, to_string(value)}
          true -> {:error, :invalid_string}
        end

      :integer when is_integer(value) ->
        {:ok, value}

      :integer when is_binary(value) ->
        Dspy.Signature.NumberParser.parse_integer(value)

      :integer ->
        {:error, :invalid_integer}

      :number when is_number(value) ->
        {:ok, value}

      :number when is_binary(value) ->
        Dspy.Signature.NumberParser.parse_number(value)

      :number ->
        {:error, :invalid_number}

      :boolean when is_boolean(value) ->
        {:ok, value}

      :boolean when is_binary(value) ->
        case String.downcase(String.trim(value)) do
          "true" -> {:ok, true}
          "false" -> {:ok, false}
          "yes" -> {:ok, true}
          "no" -> {:ok, false}
          "1" -> {:ok, true}
          "0" -> {:ok, false}
          _ -> {:error, :invalid_boolean}
        end

      :boolean ->
        {:error, :invalid_boolean}

      :json when is_map(value) or is_list(value) ->
        {:ok, value}

      :json when is_binary(value) ->
        try do
          {:ok, Jason.decode!(value)}
        rescue
          _ -> {:error, :invalid_json}
        end

      :json ->
        {:error, :invalid_json}

      :code ->
        case validate_elixir_code(value) do
          :ok -> {:ok, value}
          {:error, reason} -> {:error, {:invalid_code, reason}}
        end

      _ ->
        {:ok, value}
    end
  end

  defp validate_elixir_code(code) do
    try do
      Code.string_to_quoted!(code)
      :ok
    rescue
      error -> {:error, Exception.message(error)}
    end
  end

  defp validate_output_structure(outputs, signature) do
    expected_fields =
      signature.output_fields
      |> Enum.map(& &1.name)

    missing_fields = expected_fields -- Map.keys(outputs)

    case missing_fields do
      [] -> :ok
      missing -> {:error, {:missing_required_outputs, missing}}
    end
  end
end
