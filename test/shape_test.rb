# frozen_string_literal: true

require_relative "test_helper"

# Offline: Shape.new only configures RubyLLM; nothing here calls #cast.
class LensShapePromptTest < Minitest::Test
  def prompt_for(corpus:, framing: nil)
    Lens::Shape.new(corpus: corpus, framing: framing).send(:build_prompt)
  end

  def test_corpus_reaches_the_prompt_byte_for_byte
    corpus = "Plain prose.\n"
    prompt = prompt_for(corpus: corpus)

    assert_includes prompt, "## Source\n\nPlain prose.\n"
    refute_includes prompt, "%SOURCE%"
  end

  # Lifted from the bench corpora: rails-guides.md and writebook-app.md each
  # carry a `\\` that String#sub's replacement-string form collapsed to `\`.
  def test_double_backslash_in_corpus_survives
    corpus = %(name.sub!(/\\A.*(\\\\|\\/)/, "")\npattern: "^[\\\\-A-Za-z0-9]+$",\n)
    assert_includes prompt_for(corpus: corpus), corpus
  end

  def test_backreference_escapes_in_corpus_are_not_expanded
    corpus = %(Use '\\0', '\\&', "\\'" and '\\`' in a gsub replacement.\n)
    prompt = prompt_for(corpus: corpus)

    assert_includes prompt, corpus
    assert_equal 1, prompt.scan("Output only the numbered list").size,
                 "a \\' or \\` in the corpus must not splice the template back in"
  end

  def test_framing_is_inserted_literally
    framing = %(a reviewer of regexes like /a\\\\b/ and '\\0')
    prompt = prompt_for(corpus: "x", framing: framing)

    assert_includes prompt, "The agent operates as #{framing}."
  end

  def test_default_framing_when_nil
    assert_includes prompt_for(corpus: "x"),
                    "The agent operates as #{Lens::Shape::DEFAULT_FRAMING}."
  end

  def test_openrouter_model_id_gets_vendor_prefix_and_dotted_version
    assert_equal "anthropic/claude-sonnet-4.6", Lens::Shape.model_for("claude-sonnet-4-6", :openrouter)
  end

  def test_model_id_with_slash_or_anthropic_provider_passes_through
    assert_equal "openai/gpt-5", Lens::Shape.model_for("openai/gpt-5", :openrouter)
    assert_equal "claude-sonnet-4-6", Lens::Shape.model_for("claude-sonnet-4-6", :anthropic)
  end

  def test_unknown_provider_is_rejected
    assert_raises(ArgumentError) { Lens::Shape.new(corpus: "x", provider: :bogus) }
  end
end
