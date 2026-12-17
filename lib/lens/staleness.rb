# frozen_string_literal: true

module Lens
  # Compares the corpus about to be shaped against the one recorded in an
  # existing docs/PROVENANCE.md, so a re-cast says whether the source moved
  # since the last cast (#46 C, re-raising #19 D). Informational only: it
  # never refuses, and a missing or unparseable PROVENANCE.md yields nil.
  #
  # Only the corpus is compared for now. Once PROVENANCE.md records the
  # extraction prompt's sha (#44), a prompt change should count as stale too.
  module Staleness
    SHAPED_AT = /^- \*\*Shaped at:\*\* (\S+)/
    # Matches both the single-file line (`name` (sha256: `abc`)) and the
    # numbered per-file lines of a multi-file corpus.
    FILE_SHA = /`([^`]+)` \(sha256: `([0-9a-f]{64})`/

    module_function

    # Returns a one-line status String, or nil when there is nothing to compare.
    def status(output_dir, files)
      path = File.join(output_dir.to_s, "docs", "PROVENANCE.md")
      return nil unless File.file?(path)

      text = File.read(path)
      recorded = text.scan(FILE_SHA)
      return nil if recorded.empty?

      shaped_at = text[SHAPED_AT, 1] || "the last cast"
      current = files.map { |f| [f.basename, f.sha256] }

      if recorded == current
        "source unchanged since #{shaped_at}"
      else
        "source changed since #{shaped_at}, re-casting"
      end
    end
  end
end
