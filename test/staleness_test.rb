# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"

class LensStalenessTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir("lens-staleness-test-")
    @a = File.join(@tmp, "a.md")
    @b = File.join(@tmp, "b.md")
    File.write(@a, "alpha\n")
    File.write(@b, "beta\n")
    @out = File.join(@tmp, "out-skill")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def cast(paths)
    files = Lens::Corpus.gather(paths)[:files]
    Lens::SkillWriter.new(
      output_dir: @out, name: "out-skill", description: "Use when testing staleness.",
      body: "1. item", source_path: files.first.path, source_sha256: files.first.sha256,
      source_files: files
    ).write
  end

  def files_for(paths)
    Lens::Corpus.gather(paths)[:files]
  end

  def test_nil_without_provenance
    assert_nil Lens::Staleness.status(@out, files_for([@a]))
  end

  def test_nil_when_provenance_has_no_sha
    FileUtils.mkdir_p(File.join(@out, "docs"))
    File.write(File.join(@out, "docs", "PROVENANCE.md"), "# Provenance\n- **Source corpus:** `a.md`\n")
    assert_nil Lens::Staleness.status(@out, files_for([@a]))
  end

  def test_unchanged_single_file
    cast([@a])
    assert_match(/\Asource unchanged since \d{4}-\d\d-\d\dT/, Lens::Staleness.status(@out, files_for([@a])))
  end

  def test_changed_single_file
    cast([@a])
    File.write(@a, "alpha, edited\n")
    assert_match(/\Asource changed since .+, re-casting\z/, Lens::Staleness.status(@out, files_for([@a])))
  end

  def test_unchanged_multi_file
    cast([@a, @b])
    assert_match(/\Asource unchanged/, Lens::Staleness.status(@out, files_for([@a, @b])))
  end

  def test_changed_when_a_file_is_added
    cast([@a])
    assert_match(/changed/, Lens::Staleness.status(@out, files_for([@a, @b])))
  end

  def test_changed_when_order_differs
    cast([@a, @b])
    assert_match(/changed/, Lens::Staleness.status(@out, files_for([@b, @a])))
  end
end
