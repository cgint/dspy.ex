defmodule Dspy.Signature.JSONAdapterDemoEnvelopeTest do
  use ExUnit.Case, async: true

  alias Dspy.Example
  alias Dspy.Signature.Adapters.JSONAdapter

  defmodule Sig do
    use Dspy.Signature
    input_field(:question, :string, "Question")
    output_field(:extracted_data, :json, "Extracted data")
  end

  defmodule MultiSig do
    use Dspy.Signature
    input_field(:question, :string, "Question")
    output_field(:answer, :string, "Answer")
    output_field(:ok, :boolean, "OK")
  end

  defmodule InputSig do
    use Dspy.Signature
    input_field(:question, :json, "Question")
    output_field(:answer, :string, "Answer")
  end

  defmodule Plain do
    defstruct [:z, :a]
  end

  defp prompt(sig, demos, input \\ "LIVE") do
    JSONAdapter.format_request(sig.signature(), %{question: input}, demos, []).messages
    |> List.last()
    |> Map.fetch!(:content)
  end

  defp demo(attrs), do: Example.new(attrs)

  test "nested output is a compact envelope and round trips" do
    value = %{status: "ok", items: [nil, false, "sample"]}
    text = prompt(Sig, [demo(%{question: "Read the sample.", extracted_data: value})])
    expected = ~s({"extracted_data":{"items":[null,false,"sample"],"status":"ok"}})
    assert text =~ "Example 1:\nQuestion: Read the sample.\n" <> expected <> "\n\nQuestion: LIVE"
    refute text =~ "Extracted_data:"
    [_, envelope] = Regex.run(~r/Question: Read the sample\.\n([^\n]+)/, text)

    assert %{extracted_data: %{"items" => [nil, false, "sample"], "status" => "ok"}} =
             JSONAdapter.parse_outputs(Sig.signature(), envelope, [])
  end

  test "strings, booleans and multiple outputs use JSON escaping and no output labels" do
    text = prompt(MultiSig, [demo(%{question: "Q", answer: "a\"b\n", ok: false})])

    assert text =~
             "Example 1:\nQuestion: Q\n{\"answer\":\"a\\\"b\\n\",\"ok\":false}\n\nQuestion: LIVE"

    refute String.ends_with?(text, "Answer:")
  end

  test "encoded and plain nested structs preserve encoders and sort fallback maps" do
    value = %{outer: %Plain{z: %ReqLLM.Message.ContentPart{type: :image, data: <<1, 2>>}, a: 2}}
    text = prompt(Sig, [demo(%{question: "Q", extracted_data: value})])

    assert text =~
             ~s({"extracted_data":{"outer":{"a":2,"z":{"data":"AQI=","file_id":null,"filename":null,"media_type":null,"metadata":{},"text":null,"type":"image","url":null}}}})
  end

  test "map ordering is deterministic recursively for inputs and outputs" do
    left = Map.new([{"z", 2}, {"a", %{"y" => 1, "b" => true}}])
    right = Map.new(Enum.reverse(Map.to_list(left)))
    one = prompt(InputSig, [demo(%{question: left, answer: "yes"})])
    two = prompt(InputSig, [demo(%{question: right, answer: "yes"})])
    assert one == two
    assert one =~ ~s(Question: {"a":{"b":true,"y":1},"z":2}\n{"answer":"yes"})
    result = prompt(Sig, [demo(%{question: "Q", extracted_data: left})])
    assert result =~ ~s({"extracted_data":{"a":{"b":true,"y":1},"z":2}})
  end

  test "arrays larger than inspect's limit are complete" do
    items = Enum.to_list(1..120)
    text = prompt(Sig, [demo(%{question: "Q", extracted_data: %{items: items}})])
    expected = ~s({"extracted_data":{"items":) <> Jason.encode!(items) <> "}}"
    assert text =~ expected
    refute text =~ "..."
  end

  test "atom keys win over strings, nil is retained, and incomplete demos are skipped" do
    attrs = %{
      "question" => "wrong",
      "extracted_data" => %{wrong: true},
      question: "right",
      extracted_data: %{value: nil}
    }

    text = prompt(Sig, [demo(%{question: "skip"}), demo(attrs)])
    refute text =~ "Question: skip"
    assert text =~ "Question: right\n{\"extracted_data\":{\"value\":null}}"
    refute text =~ "wrong"
  end

  test "colliding atom and string keys inside structured values are rejected" do
    value = %{nested: %{:a => 1, "a" => 2}}

    assert_raise ArgumentError, fn ->
      prompt(Sig, [demo(%{question: "Q", extracted_data: value})])
    end
  end

  test "literal placeholders in demo input and output are never replaced" do
    text = prompt(Sig, [demo(%{question: "[input]", extracted_data: %{value: "[input]"}})])
    assert text =~ "Question: [input]\n{\"extracted_data\":{\"value\":\"[input]\"}}"
    assert String.ends_with?(text, "Question: LIVE")
  end

  test "an explicit nil output is present as null rather than skipped" do
    text = prompt(MultiSig, [demo(%{question: "Q", answer: nil, ok: true})])
    assert text =~ "Question: Q\n{\"answer\":null,\"ok\":true}"
  end

  test "transport tool calls are excluded from demo envelopes" do
    base = MultiSig.signature()

    field = %{
      name: :tool_calls,
      type: :tool_calls,
      description: "Calls",
      required: true,
      default: nil
    }

    sig = %{base | output_fields: base.output_fields ++ [field]}

    request =
      JSONAdapter.format_request(
        sig,
        %{question: "LIVE"},
        [demo(%{question: "Q", answer: "yes", ok: true, tool_calls: ["secret"]})],
        []
      )

    text = hd(request.messages).content
    assert text =~ "Question: Q\n{\"answer\":\"yes\",\"ok\":true}"
    refute text =~ "secret"
  end

  test "v0.4.10 zero-shot request message bytes remain stable across adapters" do
    input = %{
      name: :question,
      type: :string,
      description: "Question",
      required: true,
      default: nil
    }

    output = %{name: :result, type: :json, description: "Result", required: true, default: nil}

    typed =
      Map.put(output, :schema, %{
        type: :object,
        properties: %{name: %{type: :string}},
        required: [:name],
        additionalProperties: false
      })

    sig = fn out -> Dspy.Signature.new("golden", input_fields: [input], output_fields: [out]) end

    prefix =
      "Return JSON only. Return one valid JSON object conforming to this complete output contract:\n"

    suffix =
      "\nExample: {\"result\":{}}\nDo not include any other text.\n\nInput Fields:\n- question: Question\n\nOutput Fields:\n- result: Result\n\nQuestion: Q?\nResult:"

    untyped_schema =
      ~s({"additionalProperties":true,"properties":{"result":{"type":"object"}},"required":["result"],"type":"object"})

    typed_schema =
      ~s({"additionalProperties":true,"properties":{"result":{"additionalProperties":false,"properties":{"name":{"type":"string"}},"required":["name"],"type":"object"}},"required":["result"],"type":"object"})

    untyped = JSONAdapter.format_request(sig.(output), %{question: "Q?"}, [], [])

    assert untyped.output_contract["properties"]["result"] == %{
             "type" => "object",
             "additionalProperties" => true
           }

    assert JSONAdapter.format_request(sig.(typed), %{question: "Q?"}, [], []).messages == [
             %{role: "user", content: prefix <> typed_schema <> suffix}
           ]

    assert Dspy.Signature.Adapters.ChatAdapter.format_request(
             sig.(output),
             %{question: "Q?"},
             [],
             []
           ).messages == [
             %{
               role: "system",
               content:
                 "Respond with the following sections (one per required field):\n[[ ## result ## ]]"
             },
             %{role: "user", content: "Inputs:\n[[ ## question ## ]]\nQ?"}
           ]

    assert Dspy.Signature.Adapters.Default.format_request(sig.(output), %{question: "Q?"}, [], []).messages ==
             [
               %{
                 role: "user",
                 content:
                   "Follow this exact format for your response:\nResult: [your Result]\n\nInput Fields:\n- question: Question\n\nOutput Fields:\n- result: Result\n\nQuestion: Q?\nResult:"
               }
             ]

    assert untyped.messages == [%{role: "user", content: prefix <> untyped_schema <> suffix}]
  end
end
