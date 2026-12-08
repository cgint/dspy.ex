defmodule DspyReqLLMAdapterTest do
  use ExUnit.Case

  defmodule FakeContext do
    def new(messages), do: {:context, messages}
    def system(content), do: {:system, content}
    def user(content), do: {:user, content}
    def assistant(content), do: {:assistant, content}
  end

  defmodule FakeResponse do
    def text(:fake_resp), do: "hi"
    def text(:object_resp), do: nil
    def text(:empty_object_resp), do: ""
    def text(:fake_resp_with_logprobs), do: "hi"
    def text(:object_resp_with_logprobs), do: nil

    def object(:object_resp), do: %{"result" => "native"}
    def object(:empty_object_resp), do: %{"result" => "native"}
    def object(:object_resp_with_logprobs), do: %{"result" => "native"}

    def finish_reason(:fake_resp), do: :stop
    def finish_reason(:object_resp), do: :stop
    def finish_reason(:empty_object_resp), do: :stop
    def finish_reason(:fake_resp_with_logprobs), do: :stop
    def finish_reason(:object_resp_with_logprobs), do: :stop

    def usage(:fake_resp), do: %{input_tokens: 1, output_tokens: 2, total_tokens: 3}
    def usage(:object_resp), do: %{input_tokens: 4, output_tokens: 5, total_tokens: 9}
    def usage(:empty_object_resp), do: %{input_tokens: 4, output_tokens: 5, total_tokens: 9}
    def usage(:fake_resp_with_logprobs), do: %{input_tokens: 1, output_tokens: 2, total_tokens: 3}

    def usage(:object_resp_with_logprobs),
      do: %{input_tokens: 4, output_tokens: 5, total_tokens: 9}

    # provider_meta is accessed via Map.get in extract_logprobs, so we need to define it on the response struct
    # But since these are atoms, we can't add a field. We'll use a wrapper module for testing.
  end

  defmodule FakeReqLLM do
    def generate_text(model, input, opts) do
      send(self(), {:req_llm_call, model, input, opts})
      {:ok, :fake_resp}
    end
  end

  test "ReqLLM adapter maps messages -> Context and response -> Dspy.LM response shape" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "openai:gpt-4.1-mini",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse
      )

    request = %{
      messages: [
        %{role: "system", content: "You are helpful"},
        %{role: "user", content: "Say hi"},
        %{role: "assistant", content: "ok"}
      ],
      temperature: 0.2,
      max_tokens: 10,
      stop: ["END"]
    }

    assert {:ok, response} = Dspy.LM.generate(lm, request)

    assert_receive {:req_llm_call, "openai:gpt-4.1-mini",
                    {:context,
                     [{:system, "You are helpful"}, {:user, "Say hi"}, {:assistant, "ok"}]}, opts}

    assert opts[:temperature] == 0.2
    assert opts[:max_completion_tokens] == 10
    refute Keyword.has_key?(opts, :max_tokens)
    assert opts[:stop] == ["END"]

    assert get_in(response, [:choices, Access.at(0), :message, :content]) == "hi"
    assert get_in(response, [:choices, Access.at(0), :finish_reason]) == "stop"

    assert %{
             prompt_tokens: 1,
             completion_tokens: 2,
             total_tokens: 3,
             input_tokens: 1,
             output_tokens: 2
           } = response.usage
  end

  defmodule FakeGeneration do
    def generate_object(model, input, schema, opts) do
      send(self(), {:req_llm_object_call, model, input, schema, opts})
      {:ok, :object_resp}
    end
  end

  defmodule FailingGeneration do
    def generate_object(_model, _input, _schema, _opts), do: {:error, :timeout}
  end

  defmodule LeakyGeneration do
    def generate_object(_model, _input, _schema, _opts) do
      {:error,
       ReqLLM.Error.API.Request.exception(
         status: 502,
         reason: "SYNTHETIC_PROVIDER_ECHO_M1",
         request_body: "SYNTHETIC_REQUEST_MARKER_M1"
       )}
    end
  end

  defmodule EmptyTextGeneration do
    def generate_object(_model, _input, _schema, _opts), do: {:ok, :empty_object_resp}
  end

  test "ReqLLM adapter normalizes native object output as JSON text" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "google:gemini",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse,
        generation_module: FakeGeneration
      )

    contract = %{
      "type" => "object",
      "properties" => %{"result" => %{"type" => "string"}},
      "required" => ["result"]
    }

    assert {:ok, response} =
             Dspy.LM.generate(lm, %{
               messages: [%{role: "user", content: "q"}],
               output_contract: contract
             })

    assert_receive {:req_llm_object_call, "google:gemini", {:context, [{:user, "q"}]}, ^contract,
                    _}

    assert get_in(response, [:choices, Access.at(0), :message, :content]) ==
             ~s({"result":"native"})

    assert response.usage.prompt_tokens == 4
  end

  test "ReqLLM adapter encodes native object output when native text is empty" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "google:gemini",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse,
        generation_module: EmptyTextGeneration
      )

    assert {:ok, response} =
             Dspy.LM.generate(lm, %{prompt: "q", output_contract: %{"type" => "object"}})

    assert get_in(response, [:choices, Access.at(0), :message, :content]) ==
             ~s({"result":"native"})
  end

  test "ReqLLM adapter warns with the native failure reason before text fallback" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "google:gemini",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse,
        generation_module: FailingGeneration
      )

    ExUnit.CaptureLog.capture_log(fn ->
      assert {:ok, _response} =
               Dspy.LM.generate(lm, %{prompt: "q", output_contract: %{"type" => "object"}})
    end)
    |> then(fn log ->
      assert log =~ "native structured-output generation failed; falling back to text generation"
      assert log =~ ":timeout"
    end)
  end

  test "native object fallback logs the status without the provider payload" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "google:gemini",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse,
        generation_module: LeakyGeneration
      )

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:ok, _response} =
                 Dspy.LM.generate(lm, %{prompt: "q", output_contract: %{"type" => "object"}})
      end)

    assert log =~ "502"
    refute String.contains?(log, "SYNTHETIC_")
  end

  test "ReqLLM adapter retries native operation failure through text generation once" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "google:gemini",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse,
        generation_module: FailingGeneration
      )

    assert {:ok, response} =
             Dspy.LM.generate(lm, %{prompt: "q", output_contract: %{"type" => "object"}})

    assert_receive {:req_llm_call, "google:gemini", "q", _}
    assert get_in(response, [:choices, Access.at(0), :message, :content]) == "hi"
  end

  test "unsupported provider uses text fallback rather than native generation" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "anthropic:claude",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse,
        generation_module: FakeGeneration
      )

    assert {:ok, _} = Dspy.LM.generate(lm, %{prompt: "q", output_contract: %{"type" => "object"}})
    assert_receive {:req_llm_call, "anthropic:claude", "q", _}
    refute_receive {:req_llm_object_call, _, _, _, _}
  end

  test "ReqLLM adapter falls back to prompt string when no messages are provided" do
    lm =
      Dspy.LM.ReqLLM.new(
        model: "openai:gpt-4.1-mini",
        client_module: FakeReqLLM,
        context_module: FakeContext,
        response_module: FakeResponse
      )

    assert {:ok, _response} = Dspy.LM.generate(lm, %{prompt: "Hello", temperature: 0.7})

    assert_receive {:req_llm_call, "openai:gpt-4.1-mini", "Hello", opts}
    assert opts[:temperature] == 0.7
  end

  describe "logprobs extraction" do
    defmodule LogprobsResponse do
      def text(_), do: "test response"
      def finish_reason(_), do: :stop
      def usage(_), do: %{input_tokens: 10, output_tokens: 5, total_tokens: 15}
    end

    defmodule FakeReqLLMWithLogprobs do
      def generate_text(_model, _input, _opts) do
        {:ok, %{provider_meta: %{logprobs: [%{token: "hello", logprob: -0.1}]}}}
      end
    end

    test "surfaces logprobs on choices[0] when provider_meta contains them" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          client_module: FakeReqLLMWithLogprobs,
          context_module: FakeContext,
          response_module: LogprobsResponse
        )

      assert {:ok, response} = Dspy.LM.generate(lm, %{prompt: "test"})

      assert [%{logprobs: logprobs}] = response.choices
      assert is_list(logprobs)
      assert [%{token: "hello", logprob: -0.1}] = logprobs
    end

    test "omits logprobs key when provider_meta is absent" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          client_module: FakeReqLLM,
          context_module: FakeContext,
          response_module: FakeResponse
        )

      assert {:ok, response} = Dspy.LM.generate(lm, %{prompt: "test"})

      # logprobs key should not be present
      [choice] = response.choices
      refute Map.has_key?(choice, :logprobs)
    end

    defmodule FakeReqLLMNilProviderMeta do
      def generate_text(_model, _input, _opts), do: {:ok, %{provider_meta: nil}}
    end

    defmodule FakeReqLLMNilLogprobs do
      def generate_text(_model, _input, _opts), do: {:ok, %{provider_meta: %{logprobs: nil}}}
    end

    defmodule FakeObjectGenWithLogprobs do
      def generate_object(_model, _input, _contract, _opts) do
        {:ok, %{provider_meta: %{logprobs: [%{token: "{", logprob: -0.02}]}}}
      end
    end

    defmodule ObjectLogprobsResponse do
      def object(_), do: %{"answer" => "ok"}
      def text(_), do: ~s({"answer":"ok"})
      def finish_reason(_), do: :stop
      def usage(_), do: %{input_tokens: 10, output_tokens: 5, total_tokens: 15}
    end

    test "omits logprobs key when provider_meta is nil" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          client_module: FakeReqLLMNilProviderMeta,
          context_module: FakeContext,
          response_module: LogprobsResponse
        )

      assert {:ok, response} = Dspy.LM.generate(lm, %{prompt: "test"})

      [choice] = response.choices
      refute Map.has_key?(choice, :logprobs)
    end

    test "omits logprobs key when provider_meta.logprobs is nil" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          client_module: FakeReqLLMNilLogprobs,
          context_module: FakeContext,
          response_module: LogprobsResponse
        )

      assert {:ok, response} = Dspy.LM.generate(lm, %{prompt: "test"})

      [choice] = response.choices
      refute Map.has_key?(choice, :logprobs)
    end

    test "surfaces logprobs on native object responses" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          generation_module: FakeObjectGenWithLogprobs,
          context_module: FakeContext,
          response_module: ObjectLogprobsResponse
        )

      assert {:ok, response} =
               Dspy.LM.generate(lm, %{prompt: "test", output_contract: %{"type" => "object"}})

      assert [%{logprobs: [%{token: "{", logprob: -0.02}]}] = response.choices
    end
  end

  describe "finish_reason normalization" do
    test "normalizes atom finish_reason to string" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          client_module: FakeReqLLM,
          context_module: FakeContext,
          response_module: FakeResponse
        )

      assert {:ok, response} = Dspy.LM.generate(lm, %{prompt: "test"})
      [choice] = response.choices
      assert choice.finish_reason == "stop"
    end

    test "normalizes string finish_reason without modification" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          client_module: FakeReqLLM,
          context_module: FakeContext,
          response_module: DspyReqLLMAdapterTest.StringFinishReasonResponse
        )

      assert {:ok, response} = Dspy.LM.generate(lm, %{prompt: "test"})
      [choice] = response.choices
      assert choice.finish_reason == "length"
    end

    test "preserves nil finish_reason" do
      lm =
        Dspy.LM.ReqLLM.new(
          model: "openai:gpt-4.1-mini",
          client_module: FakeReqLLM,
          context_module: FakeContext,
          response_module: DspyReqLLMAdapterTest.NilFinishReasonResponse
        )

      assert {:ok, response} = Dspy.LM.generate(lm, %{prompt: "test"})
      [choice] = response.choices
      assert choice.finish_reason == nil
    end

    defmodule StringFinishReasonResponse do
      def text(_), do: "test"
      def finish_reason(_), do: "length"
      def usage(_), do: %{input_tokens: 1, output_tokens: 1, total_tokens: 2}
    end

    defmodule NilFinishReasonResponse do
      def text(_), do: "test"
      def finish_reason(_), do: nil
      def usage(_), do: %{input_tokens: 1, output_tokens: 1, total_tokens: 2}
    end
  end
end
