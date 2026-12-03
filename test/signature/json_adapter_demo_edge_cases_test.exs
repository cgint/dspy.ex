defmodule Dspy.Signature.JSONAdapterDemoEdgeCasesTest do
  use ExUnit.Case, async: true

  alias Dspy.Example
  alias Dspy.Signature.Adapters.JSONAdapter

  defmodule MultiInputSig do
    use Dspy.Signature

    input_field(:first, :string, "First")
    input_field(:second, :string, "Second")
    output_field(:answer, :string, "Answer")
  end

  defmodule StructuredSig do
    use Dspy.Signature

    input_field(:question, :string, "Question")
    output_field(:extracted_data, :json, "Extracted data")
  end

  defp prompt(sig, inputs, demos) do
    JSONAdapter.format_request(sig.signature(), inputs, demos, []).messages
    |> List.last()
    |> Map.fetch!(:content)
  end

  defp demo(attrs), do: Example.new(attrs)

  test "live input #1 value containing literal 'Second: [input]' is preserved verbatim" do
    demo = demo(%{first: "demo-first", second: "demo-second", answer: "demo-answer"})

    text =
      prompt(
        MultiInputSig,
        %{first: "Second: [input]", second: "live-second"},
        [demo]
      )

    assert text =~ "First: Second: [input]\nSecond: live-second"
    assert String.ends_with?(text, "First: Second: [input]\nSecond: live-second")
  end

  test "live input #1 value containing literal '[input]' is preserved verbatim" do
    demo = demo(%{first: "demo-first", second: "demo-second", answer: "demo-answer"})

    text =
      prompt(
        MultiInputSig,
        %{first: "[input]", second: "live-second"},
        [demo]
      )

    assert text =~ "First: [input]\nSecond: live-second"
    assert String.ends_with?(text, "First: [input]\nSecond: live-second")
  end

  test "Jason.OrderedObject with duplicate normalized string keys raises ArgumentError" do
    value = Jason.OrderedObject.new([{"a", 1}, {"a", 2}])

    assert_raise ArgumentError, ~r/colliding keys/, fn ->
      prompt(
        StructuredSig,
        %{question: "Q"},
        [demo(%{question: "Q", extracted_data: value})]
      )
    end
  end

  test "Jason.OrderedObject with colliding atom and string keys raises ArgumentError" do
    value = Jason.OrderedObject.new([{:a, 1}, {"a", 2}])

    assert_raise ArgumentError, ~r/colliding keys/, fn ->
      prompt(
        StructuredSig,
        %{question: "Q"},
        [demo(%{question: "Q", extracted_data: value})]
      )
    end
  end

  test "all-incomplete demos list omits the Examples section and still substitutes live inputs" do
    demos = [
      demo(%{first: "demo-first"}),
      demo(%{first: "demo-first", second: "demo-second"})
    ]

    text =
      prompt(
        MultiInputSig,
        %{first: "LIVE-FIRST", second: "LIVE-SECOND"},
        demos
      )

    refute text =~ "Examples:"
    refute text =~ "Example 1:"
    assert text =~ "First: LIVE-FIRST\nSecond: LIVE-SECOND"
    assert String.ends_with?(text, "First: LIVE-FIRST\nSecond: LIVE-SECOND")
  end

  test "demo inputs with empty string, false and zero are present, nil is skipped" do
    demos = [
      demo(%{first: "", second: false, answer: "ok"}),
      demo(%{first: 0, second: "", answer: "ok-zero"})
    ]

    text =
      prompt(
        MultiInputSig,
        %{first: "LIVE-FIRST", second: "LIVE-SECOND"},
        demos
      )

    assert text =~ "First: \nSecond: false"
    assert text =~ "Example 2:\nFirst: 0\nSecond: \n{\"answer\":\"ok-zero\"}"

    nil_text =
      prompt(
        MultiInputSig,
        %{first: "LIVE-FIRST", second: "LIVE-SECOND"},
        [demo(%{first: nil, second: "ok", answer: "ok"})]
      )

    refute nil_text =~ "Example 1:"
    assert nil_text =~ "First: LIVE-FIRST\nSecond: LIVE-SECOND"
  end

  test "structs with scalar Jason.Encoder implementations encode deterministically" do
    text =
      prompt(
        StructuredSig,
        %{question: "Q"},
        [demo(%{question: "Q", extracted_data: %{date: ~D[2026-01-01]}})]
      )

    assert text =~ ~s({"extracted_data":{"date":"2026-01-01"}})
    refute text =~ "~D["
  end

  test "structs with list-returning Jason.Encoder implementations encode deterministically" do
    value = Jason.OrderedObject.new([{"items", [%{b: 2, a: 1}]}])
    struct = %ListEncStruct{items: [value, "plain"]}

    text =
      prompt(
        StructuredSig,
        %{question: "Q"},
        [demo(%{question: "Q", extracted_data: %{wrapped: struct}})]
      )

    assert text =~ ~s({"extracted_data":{"wrapped":[{"items":[{"a":1,"b":2}]},"plain"]}})
    refute text =~ "ListEncStruct"
  end
end
