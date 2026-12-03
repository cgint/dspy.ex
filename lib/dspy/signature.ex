defmodule Dspy.Signature do
  @moduledoc """
  Define typed input/output interfaces for language model calls.

  Signatures specify the expected inputs and outputs for DSPy modules,
  including field types, descriptions, and validation rules.
  """

  defstruct [:name, :input_fields, :output_fields, :instructions]

  defmacro __using__(_opts) do
    quote do
      import Dspy.Signature.DSL
      @before_compile Dspy.Signature.DSL

      Module.register_attribute(__MODULE__, :input_fields, accumulate: true)
      Module.register_attribute(__MODULE__, :output_fields, accumulate: true)
      Module.register_attribute(__MODULE__, :signature_instructions, accumulate: false)
    end
  end

  @type field :: %{
          required(:name) => atom(),
          required(:type) => atom(),
          required(:description) => String.t(),
          required(:required) => boolean(),
          required(:default) => any(),
          optional(:one_of) => list()
        }

  @type t :: %__MODULE__{
          name: String.t(),
          input_fields: [field()],
          output_fields: [field()],
          instructions: String.t() | nil
        }

  @doc """
  Create a new signature.
  """
  def new(name, opts \\ []) do
    input_fields = Keyword.get(opts, :input_fields, [])
    output_fields = Keyword.get(opts, :output_fields, [])

    validate_field_names!(:input, input_fields)
    validate_field_names!(:output, output_fields)
    validate_distinct_input_output_names!(input_fields, output_fields)

    %__MODULE__{
      name: name,
      input_fields: input_fields,
      output_fields: output_fields,
      instructions: Keyword.get(opts, :instructions)
    }
  end

  @doc """
  Define a signature from a string specification.

  Supported formats:

    * "function_name(input1: type, input2: type) -> output1: type, output2: type"
    * "input1, input2 -> output1, output2: int" (types optional; default is `string`)

  """
  def define(signature_string) when is_binary(signature_string) do
    signature_string = String.trim(signature_string)

    case parse_signature_string(signature_string) do
      {:ok, {name, input_fields, output_fields}} ->
        new(name, input_fields: input_fields, output_fields: output_fields)

      {:error, _reason} ->
        case parse_arrow_signature_string(signature_string) do
          {:ok, {input_fields, output_fields}} ->
            # For arrow-style signatures we don't have a separate function name; keep
            # the original string as an identifier.
            new(signature_string, input_fields: input_fields, output_fields: output_fields)

          {:error, reason} ->
            raise ArgumentError, "Invalid signature format: #{reason}"
        end
    end
  end

  @doc """
  Generate a prompt template from the signature.

  ## Options

  - `:adapter` - a `Dspy.Signature.Adapter` module used to generate output-format instructions.

  Note: if `examples` is omitted, you may pass options as the second argument.
  """
  def to_prompt(signature, examples \\ [], opts \\ []) do
    {examples, opts} =
      cond do
        is_list(examples) and Keyword.keyword?(examples) and opts == [] -> {[], examples}
        true -> {examples, opts}
      end

    adapter = Keyword.get(opts, :adapter, Dspy.Signature.Adapters.Default)

    sections = [
      instruction_section(signature),
      adapter.format_instructions(signature, opts),
      field_descriptions_section(signature),
      examples_section(examples, signature, adapter),
      input_section(signature, adapter, examples)
    ]

    sections
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n\n")
  end

  @doc """
  Validate inputs against the signature.
  """
  def validate_inputs(signature, inputs) when is_map(inputs) do
    required_fields =
      signature.input_fields
      |> Enum.filter(& &1.required)
      |> Enum.map(& &1.name)

    missing_fields =
      required_fields
      |> Enum.reject(fn name ->
        Map.has_key?(inputs, name) or Map.has_key?(inputs, Atom.to_string(name))
      end)

    case missing_fields do
      [] -> validate_input_values(signature.input_fields, inputs)
      missing -> {:error, {:missing_fields, missing}}
    end
  end

  def validate_inputs(_signature, _inputs), do: {:error, :invalid_inputs}

  defp validate_field_names!(direction, fields) when direction in [:input, :output] do
    duplicates =
      fields
      |> Enum.map(& &1.name)
      |> Enum.frequencies()
      |> Enum.filter(fn {_name, count} -> count > 1 end)
      |> Enum.map(fn {name, _count} -> name end)

    case duplicates do
      [] ->
        :ok

      duplicates ->
        raise ArgumentError,
              "duplicate #{direction} field name(s): #{inspect(Enum.sort(duplicates))}"
    end
  end

  defp validate_distinct_input_output_names!(input_fields, output_fields) do
    input_names = MapSet.new(Enum.map(input_fields, & &1.name))
    output_names = MapSet.new(Enum.map(output_fields, & &1.name))

    collisions =
      input_names
      |> MapSet.intersection(output_names)
      |> MapSet.to_list()
      |> Enum.sort()

    case collisions do
      [] ->
        :ok

      collisions ->
        raise ArgumentError,
              "input and output fields must have distinct names; overlapping field name(s): #{inspect(collisions)}"
    end
  end

  defp all_images?(list) when is_list(list),
    do: list != [] and Enum.all?(list, &match?(%Dspy.Image{}, &1))

  defp validate_input_values(input_fields, inputs)
       when is_list(input_fields) and is_map(inputs) do
    input_fields
    |> Enum.reduce_while(:ok, fn field, :ok ->
      case fetch_input(inputs, field.name) do
        {:ok, %Dspy.Attachments{}} ->
          # Attachments are an intentional multimodal input escape hatch. They are
          # merged into request parts later, even when the signature field is
          # declared as :string for Python-DSPy-style ergonomics.
          {:cont, :ok}

        {:ok, image} when is_struct(image, Dspy.Image) ->
          # Escape hatch: non-:image fields (typically :string) still accept
          # %Dspy.Image{}; a :image field is validated as a declared type.
          if field.type == :image do
            case validate_field_value(image, field) do
              {:ok, _} -> {:cont, :ok}
              {:error, reason} -> {:halt, {:error, {:invalid_input_value, field.name, reason}}}
            end
          else
            {:cont, :ok}
          end

        {:ok, value} when is_list(value) ->
          case field.type do
            :image ->
              if all_images?(value) do
                {:cont, :ok}
              else
                {:halt, {:error, {:invalid_input_value, field.name, :invalid_image}}}
              end

            _ ->
              if all_images?(value) do
                {:cont, :ok}
              else
                case validate_field_value(value, field) do
                  {:ok, _typed_value} ->
                    {:cont, :ok}

                  {:error, reason} ->
                    {:halt, {:error, {:invalid_input_value, field.name, reason}}}
                end
              end
          end

        {:ok, value} ->
          case validate_field_value(value, field) do
            {:ok, _typed_value} -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, {:invalid_input_value, field.name, reason}}}
          end

        :error ->
          {:cont, :ok}
      end
    end)
  end

  defp fetch_input(inputs, name) when is_map(inputs) and is_atom(name) do
    case Map.fetch(inputs, name) do
      {:ok, value} -> {:ok, value}
      :error -> Map.fetch(inputs, Atom.to_string(name))
    end
  end

  @doc """
  Parse outputs according to the signature.
  """
  def parse_outputs(signature, text) do
    if signature_has_typed_outputs?(signature) do
      parse_outputs_typed(signature, text)
    else
      parse_outputs_untyped(signature, text)
    end
  end

  defp signature_has_typed_outputs?(signature) do
    Enum.any?(signature.output_fields, &Map.has_key?(&1, :schema))
  end

  defp parse_outputs_typed(signature, text) do
    with {:ok, decoded_map} <- Dspy.TypedOutputs.parse_json_object(text),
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

  defp parse_outputs_untyped(signature, text) do
    json_outputs =
      case try_parse_json_outputs(signature, text) do
        {:ok, outputs} -> outputs
        {:error, _reason} = error -> error
        :error -> %{}
      end

    with %{} = json_outputs <- json_outputs,
         outputs <- parse_label_outputs(signature.output_fields, text, json_outputs),
         %{} = outputs <- outputs,
         :ok <- validate_output_structure(outputs, signature) do
      outputs
    else
      {:error, _reason} = error -> error
      other -> {:error, {:invalid_outputs, other}}
    end
  end

  defp parse_label_outputs(output_fields, text, acc) do
    output_fields
    |> Enum.reduce_while({:ok, acc}, fn field, {:ok, acc} ->
      if Map.has_key?(acc, field.name) do
        {:cont, {:ok, acc}}
      else
        case extract_field_value(text, field) do
          {:ok, value} ->
            case validate_field_value(value, field) do
              {:ok, validated_value} ->
                {:cont, {:ok, Map.put(acc, field.name, validated_value)}}

              {:error, reason} ->
                if field.required do
                  {:halt, {:error, {:invalid_output_value, field.name, reason}}}
                else
                  {:cont, {:ok, acc}}
                end
            end

          :error ->
            {:cont, {:ok, acc}}
        end
      end
    end)
    |> case do
      {:ok, map} -> map
      {:error, _reason} = error -> error
    end
  end

  defp try_parse_json_outputs(signature, text) do
    with {:ok, json_string} <- extract_json_object(text),
         {:ok, decoded} <- Jason.decode(json_string),
         true <- is_map(decoded) do
      case map_json_to_outputs(signature, decoded) do
        {:ok, outputs} when map_size(outputs) > 0 -> {:ok, outputs}
        {:ok, _outputs} -> :error
        {:error, _reason} = error -> error
      end
    else
      _ -> :error
    end
  end

  defp extract_json_object(text) do
    trimmed = String.trim(text)

    cond do
      String.starts_with?(trimmed, "{") and String.ends_with?(trimmed, "}") ->
        {:ok, trimmed}

      true ->
        start_idx =
          case :binary.match(text, "{") do
            {idx, _len} -> idx
            :nomatch -> nil
          end

        end_idx =
          case :binary.matches(text, "}") do
            [] ->
              nil

            matches ->
              {idx, _len} = List.last(matches)
              idx
          end

        cond do
          is_nil(start_idx) or is_nil(end_idx) ->
            :error

          start_idx < end_idx ->
            {:ok, text |> :binary.part(start_idx, end_idx - start_idx + 1) |> String.trim()}

          true ->
            :error
        end
    end
  end

  defp map_json_to_outputs(signature, decoded_map) do
    signature.output_fields
    |> Enum.reduce_while({:ok, %{}}, fn field, {:ok, acc} ->
      key = Atom.to_string(field.name)

      if Map.has_key?(decoded_map, key) do
        value = Map.fetch!(decoded_map, key)

        case Map.get(field, :schema) do
          nil ->
            value
            |> normalize_json_value_for_field(field)
            |> validate_field_value(field)
            |> case do
              {:ok, validated_value} ->
                {:cont, {:ok, Map.put(acc, field.name, validated_value)}}

              {:error, reason} ->
                if field.required do
                  {:halt, {:error, {:invalid_output_value, field.name, reason}}}
                else
                  {:cont, {:ok, acc}}
                end
            end

          schema_spec ->
            case Dspy.TypedOutputs.validate_term(value, schema_spec) do
              {:ok, typed_value} ->
                {:cont, {:ok, Map.put(acc, field.name, typed_value)}}

              {:error, {:output_validation_failed, errors}} ->
                if field.required do
                  {:halt,
                   {:error, {:output_validation_failed, %{field: field.name, errors: errors}}}}
                else
                  {:cont, {:ok, acc}}
                end

              {:error, reason} ->
                if field.required do
                  {:halt, {:error, {:invalid_output_value, field.name, reason}}}
                else
                  {:cont, {:ok, acc}}
                end
            end
        end
      else
        {:cont, {:ok, acc}}
      end
    end)
    |> case do
      {:ok, map} -> {:ok, map}
      {:error, _reason} = error -> error
    end
  end

  defp normalize_json_value_for_field(value, field) do
    case field.type do
      :string ->
        if is_binary(value), do: value, else: to_string(value)

      :number ->
        if is_number(value), do: value, else: value

      :integer ->
        if is_integer(value), do: value, else: value

      :boolean ->
        if is_boolean(value), do: value, else: value

      :json ->
        value

      :code ->
        if is_binary(value), do: value, else: to_string(value)

      _ ->
        value
    end
  end

  defp instruction_section(%{instructions: nil}), do: nil

  defp instruction_section(%{instructions: instructions}) do
    "Instructions: #{instructions}"
  end

  defp field_descriptions_section(signature) do
    input_desc = describe_fields("Input", signature.input_fields)
    output_desc = describe_fields("Output", signature.output_fields)

    [input_desc, output_desc]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n\n")
  end

  defp describe_fields(_label, []), do: nil

  defp describe_fields(label, fields) do
    field_lines =
      fields
      |> Enum.map(fn field ->
        constraint_suffix =
          case Map.get(field, :one_of) do
            list when is_list(list) and list != [] ->
              " (one of: #{Enum.map_join(list, ", ", &to_string/1)})"

            _ ->
              ""
          end

        "- #{field.name}: #{field.description}#{constraint_suffix}"
      end)
      |> Enum.join("\n")

    "#{label} Fields:\n#{field_lines}"
  end

  defp examples_section([], _signature, _adapter), do: nil

  defp examples_section(examples, signature, adapter) do
    if adapter_owns_examples?(adapter) do
      # Adapter-owned few-shot demo rendering (e.g. the JSON adapter renders
      # structured demo values as deterministic JSON envelopes instead of the
      # label-based generic format). Keep the same section order.
      case adapter.format_examples(signature, examples) do
        text when is_binary(text) ->
          if text == "", do: nil, else: "Examples:\n\n#{text}"

        _ ->
          generic_examples_section(examples, signature)
      end
    else
      generic_examples_section(examples, signature)
    end
  end

  defp generic_examples_section(examples, signature) do
    example_text =
      examples
      |> Enum.with_index(1)
      |> Enum.map(fn {example, idx} ->
        format_example(example, signature, idx)
      end)
      |> Enum.join("\n\n")

    "Examples:\n\n#{example_text}"
  end

  defp adapter_owns_examples?(adapter) do
    Code.ensure_loaded?(adapter) and function_exported?(adapter, :format_examples, 2)
  end

  defp format_example(example, signature, idx) do
    input_text = format_fields(example, signature.input_fields)
    output_text = format_fields(example, signature.output_fields)

    "Example #{idx}:\n#{input_text}\n#{output_text}"
  end

  defp format_fields(example, fields) do
    fields
    |> Enum.map(fn field ->
      # H15 (S3): the canonical accessor renders string-keyed demo values too;
      # the "" default keeps atom-keyed prompts byte-identical (MR3b pins it).
      # Plain-map demos (R3) remain out of scope: a bare map with no :attrs
      # raises, exactly as today.
      value = Dspy.Attrs.get(example, field.name, "")
      value = format_field_value(value)
      "#{String.capitalize(Atom.to_string(field.name))}: #{value}"
    end)
    |> Enum.join("\n")
  end

  defp format_field_value(value) when is_binary(value), do: value
  defp format_field_value(value) when is_atom(value), do: Atom.to_string(value)
  defp format_field_value(value) when is_number(value), do: to_string(value)

  defp format_field_value(%_{} = value) do
    case Jason.encode(value) do
      {:ok, json} ->
        json

      {:error, _reason} ->
        # Many structs (including `JSV.defschema/1` structs) do not derive
        # `Jason.Encoder` by default, but can still be represented as JSON by
        # encoding their plain map form.
        case Jason.encode(Map.from_struct(value)) do
          {:ok, json} -> json
          {:error, _reason2} -> inspect(value, pretty: false, limit: 100, sort_maps: true)
        end
    end
  end

  defp format_field_value(value) when is_list(value) or is_map(value) do
    # Keep this deterministic + single-line to avoid surprising prompt formatting.
    inspect(value, pretty: false, limit: 100, sort_maps: true)
  end

  defp format_field_value(value), do: inspect(value, pretty: false, limit: 100, sort_maps: true)

  defp input_section(signature, adapter, examples) do
    # A few-shot JSON request owns its live-input section: input fields with
    # the [input] placeholder and no trailing output labels (the few-shot
    # prompt must not suggest literal output labels after the live input).
    if examples != [] and
         Code.ensure_loaded?(adapter) and function_exported?(adapter, :format_live_section, 1) do
      adapter.format_live_section(signature)
    else
      generic_input_section(signature)
    end
  end

  defp generic_input_section(signature) do
    placeholder_inputs =
      signature.input_fields
      |> Enum.map(fn field ->
        "#{String.capitalize(Atom.to_string(field.name))}: [input]"
      end)
      |> Enum.join("\n")

    output_labels =
      signature.output_fields
      |> Enum.map(fn field ->
        "#{String.capitalize(Atom.to_string(field.name))}:"
      end)
      |> Enum.join("\n")

    "#{placeholder_inputs}\n#{output_labels}"
  end

  defp extract_field_value(text, field) do
    field_name = String.capitalize(Atom.to_string(field.name))

    # Try multiple patterns to be more flexible
    patterns = [
      # Original pattern
      ~r/#{field_name}:\s*(.+?)(?=\n[A-Z][a-z]*:|$)/s,
      # Simple pattern to end of line
      ~r/#{field_name}:\s*(.+)/,
      # Allow spaces around colon
      ~r/#{field_name}\s*:\s*(.+)/,
      # Without colon
      ~r/#{field_name}\s*(.+)/
    ]

    result =
      Enum.find_value(patterns, fn pattern ->
        case Regex.run(pattern, text, capture: :all_but_first) do
          [value] -> {:ok, String.trim(value)}
          nil -> nil
        end
      end)

    result || :error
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

  # Strict string parsing for :integer / :number output fields.
  # The single source of truth is Dspy.Signature.NumberParser (H12 SS3,
  # Horst Ruling 1 2026-09-29): all three parser copies (this module,
  # Adapters.Chat, Adapters.JSON) MUST call into it so the verdicts stay in
  # lockstep. Do NOT re-implement the logic inline here.
  defp validate_field_type(value, type) do
    case type do
      :image when is_struct(value, Dspy.Image) ->
        {:ok, value}

      :image when is_list(value) and value != [] ->
        if Enum.all?(value, &match?(%Dspy.Image{}, &1)) do
          {:ok, value}
        else
          {:error, :invalid_image}
        end

      :image ->
        {:error, :invalid_image}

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

      :tool when is_map(value) ->
        {:ok, value}

      :tool ->
        {:error, :invalid_tool}

      :tools when is_list(value) ->
        {:ok, value}

      :tools ->
        {:error, :invalid_tools}

      :tool_calls when is_list(value) ->
        {:ok, value}

      :tool_calls ->
        {:error, :invalid_tool_calls}

      :code ->
        case validate_elixir_code(value) do
          :ok -> {:ok, value}
          {:error, reason} -> {:error, {:invalid_code, reason}}
        end

      # Default: accept as string
      _ ->
        {:ok, value}
    end
  end

  defp validate_output_structure(outputs, signature) do
    required_fields =
      signature.output_fields
      |> Enum.filter(& &1.required)
      |> Enum.map(& &1.name)

    missing_fields = required_fields -- Map.keys(outputs)

    case missing_fields do
      [] -> :ok
      missing -> {:error, {:missing_required_outputs, missing}}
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

  # Parse arrow signature strings like "input1, input2 -> output1, output2: int".
  #
  # Types are optional; when omitted, we default to `string`.
  defp parse_arrow_signature_string(signature_string) do
    clean_string = signature_string |> String.trim() |> String.replace(~r/\s+/, " ")

    case String.split(clean_string, "->", parts: 2) do
      [inputs_part, outputs_part] ->
        with {:ok, input_fields} <- parse_arrow_fields(String.trim(inputs_part), :string),
             {:ok, output_fields} <- parse_arrow_fields(String.trim(outputs_part), :string) do
          {:ok, {input_fields, output_fields}}
        else
          error -> error
        end

      _ ->
        {:error, "Invalid arrow signature format - expected 'inputs -> outputs'"}
    end
  end

  defp parse_arrow_fields(fields_str, default_type) do
    fields_str
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.reduce_while({:ok, []}, fn field_str, {:ok, acc} ->
      case parse_arrow_field(field_str, default_type) do
        {:ok, field} -> {:cont, {:ok, [field | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, fields} -> {:ok, Enum.reverse(fields)}
      error -> error
    end
  end

  defp parse_arrow_field(field_str, default_type) do
    case String.split(field_str, ":", parts: 2) do
      [name, type] ->
        name = name |> String.trim() |> safe_field_atom!()
        type = type |> String.trim() |> normalize_type()

        {:ok,
         %{
           name: name,
           type: type,
           description: humanize_field_name(name),
           required: true,
           default: nil
         }}

      [name] ->
        name = String.trim(name)

        if name == "" do
          {:error, "Invalid field format - empty field name"}
        else
          name = safe_field_atom!(name)

          {:ok,
           %{
             name: name,
             type: default_type,
             description: humanize_field_name(name),
             required: true,
             default: nil
           }}
        end

      _ ->
        {:error, "Invalid field format"}
    end
  end

  # Parse signature string like "func_name(input1: type, input2: type) -> output1: type, output2: type"
  defp parse_signature_string(signature_string) do
    # Clean up the string
    clean_string = signature_string |> String.trim() |> String.replace(~r/\s+/, " ")

    # Split on "->" to get inputs and outputs
    case String.split(clean_string, "->", parts: 2) do
      [input_part, output_part] ->
        with {:ok, {name, input_fields}} <- parse_input_part(String.trim(input_part)),
             {:ok, output_fields} <- parse_output_part(String.trim(output_part)) do
          {:ok, {name, input_fields, output_fields}}
        else
          error -> error
        end

      [input_part] ->
        # No outputs specified
        case parse_input_part(String.trim(input_part)) do
          {:ok, {name, input_fields}} -> {:ok, {name, input_fields, []}}
          error -> error
        end

      _ ->
        {:error, "Multiple '->' found in signature"}
    end
  end

  defp parse_input_part(input_part) do
    # Extract function name and parameters
    case Regex.run(~r/^(\w+)\s*\((.*)\)$/, input_part) do
      [_, name, params_str] ->
        case parse_fields(params_str) do
          {:ok, fields} -> {:ok, {name, fields}}
          error -> error
        end

      nil ->
        {:error, "Invalid input format - expected 'function_name(params)'"}
    end
  end

  defp parse_output_part(output_part) do
    parse_fields(output_part)
  end

  defp parse_fields(""), do: {:ok, []}

  defp parse_fields(fields_str) do
    fields_str
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.reduce_while({:ok, []}, fn field_str, {:ok, acc} ->
      case parse_single_field(field_str) do
        {:ok, field} -> {:cont, {:ok, [field | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, fields} -> {:ok, Enum.reverse(fields)}
      error -> error
    end
  end

  defp parse_single_field(field_str) do
    case String.split(field_str, ":", parts: 2) do
      [name, type] ->
        name = name |> String.trim() |> safe_field_atom!()
        type = type |> String.trim() |> normalize_type()

        {:ok,
         %{
           name: name,
           type: type,
           description: humanize_field_name(name),
           required: true,
           default: nil
         }}

      _ ->
        {:error, "Invalid field format - expected 'name: type'"}
    end
  end

  defp normalize_type("str"), do: :string
  defp normalize_type("string"), do: :string
  defp normalize_type("int"), do: :integer
  defp normalize_type("integer"), do: :integer
  defp normalize_type("float"), do: :number
  defp normalize_type("number"), do: :number
  defp normalize_type("bool"), do: :boolean
  defp normalize_type("boolean"), do: :boolean
  defp normalize_type("json"), do: :json
  defp normalize_type("code"), do: :code
  defp normalize_type("image"), do: :image
  defp normalize_type("tool"), do: :tool
  defp normalize_type("tools"), do: :tools
  defp normalize_type("tool_calls"), do: :tool_calls

  defp normalize_type(type) do
    raise ArgumentError, "Unknown field type: #{inspect(type)}"
  end

  # NOTE: This is used for parsing *developer-provided* signature strings.
  # We intentionally avoid creating new atoms here; signature strings should not
  # be fed by untrusted input.
  #
  # If you hit this error, ensure you use atom keys like `%{field: ...}` in your
  # code (so the atom exists), or define your signature via `use Dspy.Signature`.
  defp safe_field_atom!(name) when is_binary(name) do
    name = String.trim(name)

    if name == "" do
      raise ArgumentError, "Invalid field name: empty"
    end

    try do
      String.to_existing_atom(name)
    rescue
      ArgumentError ->
        raise ArgumentError,
              "Unknown field atom #{inspect(name)} in signature string; " <>
                "use module-based signatures or ensure the atom exists in your code"
    end
  end

  defp humanize_field_name(atom) do
    atom
    |> Atom.to_string()
    |> String.replace("_", " ")
    |> String.split()
    |> Enum.map(&String.capitalize/1)
    |> Enum.join(" ")
  end
end
