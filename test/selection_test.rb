# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"

# Offline scorer only. The model call in bin/eval --select is a manual eval,
# never a test, per WORLD.md's offline-suite constraint.
class LensSelectionTest < Minitest::Test
  S = Lens::Selection

  def skill(name, description)
    "---\nname: #{name}\ndescription: \"#{description}\"\n---\n\nbody\n"
  end

  def test_cards_reads_child_skill_dirs_and_a_skill_dir_itself
    Dir.mktmpdir do |root|
      %w[alpha beta].each do |n|
        FileUtils.mkdir_p(File.join(root, "cast", n))
        File.write(File.join(root, "cast", n, "SKILL.md"), skill(n, "#{n} desc"))
      end
      FileUtils.mkdir_p(File.join(root, "decoy"))
      File.write(File.join(root, "decoy", "SKILL.md"), skill("gamma", "g"))

      cards = S.cards(File.join(root, "cast"), File.join(root, "decoy"))
      assert_equal %w[alpha beta gamma], cards.map(&:name)
      assert_equal "alpha desc", cards.first.description
    end
  end

  def test_cards_rejects_duplicate_names
    Dir.mktmpdir do |root|
      %w[a b].each do |d|
        FileUtils.mkdir_p(File.join(root, d))
        File.write(File.join(root, d, "SKILL.md"), skill("same", "x"))
      end
      assert_raises(ArgumentError) { S.cards(File.join(root, "a"), File.join(root, "b")) }
    end
  end

  def test_card_from_requires_frontmatter
    assert_raises(ArgumentError) { S.card_from("no frontmatter here") }
  end

  def test_committed_lemans_casts_parse
    dir = File.expand_path("../bench/lemans", __dir__)
    names = S.cards(*%w[lens lens-app lens-process].map { |d| File.join(dir, d) }).map(&:name)
    assert_equal 3, names.uniq.size
  end

  def test_question_lists_catalog_in_order_and_quotes_the_prompt
    cards = [S::Card.new(name: "beta", description: "b desc"), S::Card.new(name: "alpha", description: "a desc")]
    q = S.question(cards, "fix the N+1 in posts#index")
    assert_operator q.index("name: beta"), :<, q.index("name: alpha")
    assert_includes q, "fix the N+1 in posts#index"
    assert_includes q, '"none"'
  end

  def test_catalog_is_seeded
    cards = %w[a b c d e f].map { |n| S::Card.new(name: n, description: n) }
    assert_equal S.catalog(cards, seed: 7), S.catalog(cards, seed: 7)
    assert_equal cards.map(&:name).sort, S.catalog(cards, seed: 7).map(&:name).sort
  end

  def test_prompts_parse_and_validate
    text = "# comment\n\nalpha\tfix the N+1\nnone\twrite a haiku\n"
    prompts = S.prompts(text, %w[alpha beta])
    assert_equal [%w[alpha fix\ the\ N+1], ["none", "write a haiku"]], prompts.map { |p| [p.expected, p.text] }
    assert_raises(ArgumentError) { S.prompts("zeta\tx\n", %w[alpha]) }
    assert_raises(ArgumentError) { S.prompts("alpha no tab\n", %w[alpha]) }
  end

  def test_parse_pick_normalizes
    names = %w[rails-idiom-discipline other]
    assert_equal "rails-idiom-discipline", S.parse_pick("`Rails-Idiom-Discipline`.\nbecause...", names)
    assert_equal "none", S.parse_pick("None", names)
    assert_nil S.parse_pick("I would pick the Rails one", names)
  end

  def test_score_counts_none_and_sibling_as_misses
    a = S::Prompt.new(expected: "a", text: "x")
    b = S::Prompt.new(expected: "b", text: "y")
    result = S.score([[a, "a"], [a, "b"], [a, "none"], [a, nil], [b, "b"]])
    assert_equal({ total: 4, hit: 1, none: 1, sibling: 1, invalid: 1 }, result[:per_skill]["a"])
    assert_equal 5, result[:total]
    assert_in_delta 0.4, result[:accuracy]
  end
end
