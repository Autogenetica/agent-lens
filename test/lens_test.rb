# frozen_string_literal: true

require_relative "test_helper"

class LensVersionTest < Minitest::Test
  def test_has_a_version
    refute_nil Lens::VERSION
    assert_match(/\A\d+\.\d+\.\d+\z/, Lens::VERSION)
  end
end

class LensValidatorNameTest < Minitest::Test
  def test_accepts_valid_kebab_case_name
    Lens::Validator.validate_name!("ruby-rails-discipline")
  end

  def test_accepts_single_word
    Lens::Validator.validate_name!("microeconomics")
  end

  def test_rejects_uppercase
    assert_raises(Lens::Validator::InvalidName) do
      Lens::Validator.validate_name!("Ruby-Rails")
    end
  end

  def test_rejects_leading_hyphen
    assert_raises(Lens::Validator::InvalidName) do
      Lens::Validator.validate_name!("-ruby")
    end
  end

  def test_rejects_trailing_hyphen
    assert_raises(Lens::Validator::InvalidName) do
      Lens::Validator.validate_name!("ruby-")
    end
  end

  def test_rejects_consecutive_hyphens
    assert_raises(Lens::Validator::InvalidName) do
      Lens::Validator.validate_name!("ruby--rails")
    end
  end

  def test_rejects_underscores
    assert_raises(Lens::Validator::InvalidName) do
      Lens::Validator.validate_name!("ruby_rails")
    end
  end

  def test_rejects_too_long_name
    too_long = "a" * 65
    assert_raises(Lens::Validator::InvalidName) do
      Lens::Validator.validate_name!(too_long)
    end
  end

  def test_accepts_64_chars
    Lens::Validator.validate_name!("a" * 64)
  end

  def test_rejects_nil
    assert_raises(Lens::Validator::InvalidName) do
      Lens::Validator.validate_name!(nil)
    end
  end
end

class LensValidatorDescriptionTest < Minitest::Test
  def test_accepts_typical_description
    desc = "A skill that helps the agent apply specific principles when the user " \
           "is discussing pricing strategy."
    Lens::Validator.validate_description!(desc)
  end

  def test_accepts_at_max_length
    Lens::Validator.validate_description!("a" * 1024)
  end

  def test_rejects_over_max_length
    assert_raises(Lens::Validator::InvalidDescription) do
      Lens::Validator.validate_description!("a" * 1025)
    end
  end

  def test_rejects_empty
    assert_raises(Lens::Validator::InvalidDescription) do
      Lens::Validator.validate_description!("")
    end
  end

  def test_rejects_whitespace_only
    assert_raises(Lens::Validator::InvalidDescription) do
      Lens::Validator.validate_description!("   \n   ")
    end
  end

  def test_rejects_nil
    assert_raises(Lens::Validator::InvalidDescription) do
      Lens::Validator.validate_description!(nil)
    end
  end
end

class LensSkillWriterTest < Minitest::Test
  def setup
    @tmp_dir = Dir.mktmpdir("lens-skill-writer-test-")
    @output_dir = File.join(@tmp_dir, "test-skill")
  end

  def teardown
    FileUtils.rm_rf(@tmp_dir) if File.exist?(@tmp_dir)
  end

  def test_writes_skill_md_and_provenance
    writer = Lens::SkillWriter.new(
      output_dir: @output_dir,
      name: "test-skill",
      description: "A test skill for verifying the writer produces valid agentskills.io output. Use this skill whenever testing.",
      body: "1. **Test item** — MUST verify: if testing, have you asserted something?",
      license: "MIT",
      framing: "a test runner",
      source_files: [Lens::Corpus::Entry.new(path: "/path/to/source.md", basename: "source.md", sha256: "abc123", bytes: 10)],
      model: "claude-sonnet-4-6"
    )

    paths = writer.write

    assert File.exist?(paths[:skill_path]), "SKILL.md should exist"
    assert File.exist?(paths[:provenance_path]), "PROVENANCE.md should exist"

    skill_content = File.read(paths[:skill_path])
    assert_match(/^---$/, skill_content, "should have YAML frontmatter")
    assert_match(/^name: test-skill$/, skill_content)
    assert_match(/^description: "/, skill_content)
    assert_match(/\*\*Test item\*\*/, skill_content, "should include body")

    provenance = File.read(paths[:provenance_path])
    assert_match(/Provenance — test-skill/, provenance)
    assert_match(/\*\*Source corpus:\*\* `source\.md`/, provenance)
    refute_match(%r{/path/to/source\.md}, provenance, "must not record the absolute corpus path")
  end

  def test_provenance_records_corpus_sha256
    corpus_path = File.join(@tmp_dir, "corpus.md")
    File.write(corpus_path, "Sandi says: small objects.\n")
    expected = Digest::SHA256.file(corpus_path).hexdigest

    writer = Lens::SkillWriter.new(
      output_dir: @output_dir,
      name: "test-skill",
      description: "A test skill for verifying the writer records a content hash in the provenance file.",
      body: "1. **Test item** — MUST verify: something.",
      source_files: Lens::Corpus.gather([corpus_path])[:files]
    )
    provenance = File.read(writer.write[:provenance_path])

    assert_match(/\*\*Source corpus:\*\* `corpus\.md` \(sha256: `#{expected}`\)/, provenance)
    refute_match(Regexp.new(Regexp.escape(@tmp_dir)), provenance, "must not leak the temp dir")
  end

  # The writer trusts the entry's hash; it never re-reads the corpus from disk.
  def test_provenance_takes_sha256_from_the_entry_not_the_disk
    writer = Lens::SkillWriter.new(
      output_dir: @output_dir,
      name: "test-skill",
      description: "A test skill for verifying the entry's sha256 is used without hashing the path.",
      body: "1. **Test item** — MUST verify: something.",
      source_files: [Lens::Corpus::Entry.new(path: "/nowhere/source.md", basename: "source.md", sha256: "abc123", bytes: 3)]
    )
    provenance = File.read(writer.write[:provenance_path])

    assert_match(/`source\.md` \(sha256: `abc123`\)/, provenance)
  end

  def test_skill_md_and_provenance_share_one_shaped_at
    writer = Lens::SkillWriter.new(
      output_dir: @output_dir,
      name: "test-skill",
      description: "A test skill for verifying both files record the same cast time.",
      body: "1. **Test item** — MUST verify: something.",
      shaped_at: Time.utc(2026, 12, 15, 23, 59, 59) + 0.9999
    )
    paths = writer.write

    assert_match(/^  shaped-at: "2026-12-15T23:59:59Z"$/, File.read(paths[:skill_path]))
    assert_match(/^- \*\*Shaped at:\*\* 2026-12-15T23:59:59Z$/, File.read(paths[:provenance_path]))
  end

  # A clock that advances one second per read: with two Time.now calls the
  # files would disagree, so this fails on the old code every time.
  def test_default_shaped_at_reads_the_clock_once
    ticks = [Time.utc(2026, 12, 15, 12, 0, 0), Time.utc(2026, 12, 15, 12, 0, 1)]
    original = Time.method(:now)
    Time.singleton_class.send(:define_method, :now) { ticks.shift || original.call }

    paths = Lens::SkillWriter.new(
      output_dir: @output_dir,
      name: "test-skill",
      description: "A test skill for verifying the default cast time is shared.",
      body: "1. **Test item** — MUST verify: something."
    ).write

    skill_at = File.read(paths[:skill_path])[/^  shaped-at: "(\S+)"$/, 1]
    provenance_at = File.read(paths[:provenance_path])[/^- \*\*Shaped at:\*\* (\S+)$/, 1]
    assert_equal "2026-12-15T12:00:00Z", skill_at
    assert_equal skill_at, provenance_at
  ensure
    Time.singleton_class.send(:define_method, :now, original) if original
  end

  def test_shaped_at_does_not_mutate_the_callers_time
    local = Time.new(2026, 12, 15, 7, 0, 0, "-05:00")
    Lens::SkillWriter.new(
      output_dir: @output_dir,
      name: "test-skill",
      description: "A test skill for verifying the caller's Time is left alone.",
      body: "1. **Test item** — MUST verify: something.",
      shaped_at: local
    ).write

    refute local.utc?, "shaped_at: must not be converted to UTC in place"
  end

  def test_rejects_invalid_name_at_write_time
    writer = Lens::SkillWriter.new(
      output_dir: @output_dir,
      name: "Invalid_Name",
      description: "valid description",
      body: "body"
    )
    assert_raises(Lens::Validator::InvalidName) { writer.write }
  end
end
