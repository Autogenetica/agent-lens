# frozen_string_literal: true

require "digest"
require "fileutils"
require "time"

module Lens
  # Writes the shaped lens to disk as an agentskills.io-compliant Agent Skill
  # directory. Generates the YAML frontmatter, embeds the extracted checklist
  # body, and writes a provenance record documenting how the lens was cast.
  class SkillWriter
    HEADER = <<~HEADER
      Before responding to the user, internally verify each applicable item
      below. These are pre-response checks — if the condition applies to the
      conversation, confirm you have addressed the principle before sending
      your answer. Cite the item by its short bold name when an answer turns
      on it (e.g., *"Per **<item name>**, I'd suggest..."*).
    HEADER

    def initialize(output_dir:, name:, description:, body:, license: "Pending review", framing: nil, source_path: nil, source_sha256: nil, source_files: [], model: nil, shaped_at: nil)
      @output_dir = output_dir
      @name = name
      @description = description
      @body = body
      @license = license
      @framing = framing
      @source_path = source_path
      @source_sha256 = source_sha256
      @source_files = source_files
      @model = model
      @shaped_at = shaped_at
    end

    def write
      Validator.validate_name!(@name)
      Validator.validate_description!(@description)

      # One clock read per cast: SKILL.md's `shaped-at` and PROVENANCE.md's
      # "Shaped at" record the same event, so they must not straddle a
      # second boundary and disagree.
      stamp = (@shaped_at || Time.now).getutc.iso8601

      FileUtils.mkdir_p(@output_dir)
      skill_path = File.join(@output_dir, "SKILL.md")
      File.write(skill_path, render_skill_md(stamp))

      docs_dir = File.join(@output_dir, "docs")
      FileUtils.mkdir_p(docs_dir)
      provenance_path = File.join(docs_dir, "PROVENANCE.md")
      File.write(provenance_path, render_provenance(stamp))

      { skill_path: skill_path, provenance_path: provenance_path }
    end

    private

    def render_skill_md(stamp)
      <<~MD
        ---
        name: #{@name}
        description: #{yaml_escape(@description)}
        license: #{yaml_escape(@license)}
        metadata:
          shaped-by: "agent-lens v#{Lens::VERSION}"
          shaped-at: "#{stamp}"
          source-corpus: #{yaml_escape(source_corpus_label)}
          model: #{yaml_escape(@model || "unknown")}
        ---

        # #{title_case(@name)}

        #{HEADER.strip}

        ---

        #{@body.strip}
      MD
    end

    def render_provenance(stamp)
      <<~MD
        # Provenance — #{@name}

        - **Shaped by:** [agent-lens](https://github.com/Autogenetica/agent-lens) v#{Lens::VERSION}
        - **Shaped at:** #{stamp}
        - **Source corpus:** #{render_source_corpus}#{render_source_files}
        - **Model:** `#{@model || "unknown"}`
        - **Framing:** #{@framing ? "`#{@framing}`" : "(default)"}

        ## How this lens was cast

        A single LLM completion read the source corpus and produced a 10–15 item
        RFC-2119 pre-response verification checklist. Each item names a specific
        behavior the agent should verify before responding to a user whose
        conversation falls within its trigger conditions.

        The extraction prompt and operating discipline come from the
        [agent training program](https://github.com/codenamev/agent-training-program)'s
        validated single-call pipeline (Claims 7–12 in `docs/THESIS.md`).

        ## Review status

        First-pass auto-cast. Human review pass is recommended before
        distribution — check for faithfulness to the source, completeness of
        coverage, and trigger-condition breadth.
      MD
    end

    def source_basename
      return "unknown" if @source_path.nil?
      File.basename(@source_path.to_s)
    end

    def multi_file?
      @source_files.size > 1
    end

    # Frontmatter `source-corpus` stays a string per spec: the first file's
    # basename, plus a "(+N files)" tail when the corpus spanned several (#17).
    def source_corpus_label
      return source_basename unless multi_file?

      extra = @source_files.size - 1
      "#{@source_files.first.basename} (+#{extra} #{extra == 1 ? 'file' : 'files'})"
    end

    # One line per file, in the order they were concatenated, each pinned by
    # its own sha256 — the thing the `cat` workaround could never record.
    def render_source_files
      return "" unless multi_file?

      lines = @source_files.each_with_index.map do |f, i|
        "  #{i + 1}. `#{f.basename}` (sha256: `#{f.sha256}`, #{f.bytes} bytes)"
      end
      "\n#{lines.join("\n")}"
    end

    # PROVENANCE.md identifies the corpus by basename + content hash, never by
    # the absolute path the author typed at cast time: the hash pins the exact
    # source regardless of where it lived, and the path would ship the
    # author's filesystem layout inside a published skill (#7).
    def render_source_corpus
      return "(unknown)" if @source_path.nil?
      return "#{@source_files.size} files, concatenated in this order:" if multi_file?

      sha = source_sha256
      sha ? "`#{source_basename}` (sha256: `#{sha}`)" : "`#{source_basename}`"
    end

    def source_sha256
      return @source_sha256 if @source_sha256
      return nil unless @source_path && File.file?(@source_path.to_s)

      Digest::SHA256.file(@source_path.to_s).hexdigest
    end

    def title_case(slug)
      slug.split("-").map(&:capitalize).join(" ")
    end

    YAML_ESCAPES = {
      "\\" => "\\\\", '"' => "\\\"", "\n" => "\\n", "\r" => "\\r", "\t" => "\\t",
      "\u0085" => "\\N", " " => "\\L", " " => "\\P"
    }.freeze
    # C0 and C1 controls, DEL, YAML's extra line breaks, and the two
    # noncharacters Psych refuses even inside a quoted scalar.
    YAML_ESCAPE_RE = /[\\"\u0000-\u001f\u007f-\u009f  ￾￿]/.freeze

    # YAML double-quoted scalar for frontmatter values. Escapes backslash,
    # double quote, and every control or line-break character, so no value
    # (a --description flag, a model id, a corpus filename) can end the
    # string early or start a new frontmatter key. Uses the block form of
    # gsub: in a replacement *string*, "\\\\" collapses back to one
    # backslash, which is the bug this replaced.
    def yaml_escape(value)
      escaped = value.to_s.gsub(YAML_ESCAPE_RE) do |c|
        YAML_ESCAPES.fetch(c) { c.ord <= 0xFF ? format("\\x%02X", c.ord) : format("\\u%04X", c.ord) }
      end
      %("#{escaped}")
    end
  end
end
