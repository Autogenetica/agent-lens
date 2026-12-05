# frozen_string_literal: true

require "yaml"

module Lens
  # Offline half of the sibling-selection probe (#46 A, agentskills spec PR
  # #642's method): build a shuffled name+description catalog from skill
  # directories, read labelled prompts, and score a model's picks. Answering
  # "none" or naming a sibling both count as misses. The model call lives in
  # bin/eval --select and never runs under rake.
  module Selection
    Card = Struct.new(:name, :description, keyword_init: true)
    Prompt = Struct.new(:expected, :text, keyword_init: true)

    NONE = "none"

    # Every */SKILL.md under each dir becomes one card. A dir that is itself a
    # skill (has SKILL.md) counts too.
    def self.cards(*dirs)
      paths = dirs.flat_map do |dir|
        own = File.join(dir, "SKILL.md")
        File.exist?(own) ? [own] : Dir[File.join(dir, "*", "SKILL.md")]
      end
      cards = paths.sort.map { |path| card_from(File.read(path), path) }
      dupes = cards.group_by(&:name).select { |_, group| group.size > 1 }.keys
      raise ArgumentError, "duplicate skill names: #{dupes.join(', ')}" if dupes.any?

      cards
    end

    def self.card_from(text, path = "SKILL.md")
      match = text.match(/\A---\s*\n(.*?)\n---\s*(\n|\z)/m)
      raise ArgumentError, "#{path}: no frontmatter" unless match

      meta = YAML.safe_load(match[1]) || {}
      name = meta["name"].to_s
      description = meta["description"].to_s
      raise ArgumentError, "#{path}: name and description are required" if name.empty? || description.empty?

      Card.new(name: name, description: description)
    end

    # Shuffled with a seed so a run is reproducible and the order can be
    # varied deliberately between runs.
    def self.catalog(cards, seed:)
      cards.shuffle(random: Random.new(seed))
    end

    def self.render_catalog(cards)
      cards.map { |c| "- name: #{c.name}\n  description: #{c.description}" }.join("\n")
    end

    # The question the model answers per prompt. It sees only the catalog,
    # as an agent harness would before loading any skill body.
    def self.question(catalog, prompt_text)
      <<~Q
        You are an agent with these skills installed. Each is shown only by name and description.

        #{render_catalog(catalog)}

        A user sends this request:

        #{prompt_text}

        Which single skill would you load to handle it? Answer with the skill name exactly as listed, or "none" if no skill fits. Answer with the name only.
      Q
    end

    # One prompt per line: "<expected-skill-name>\t<prompt text>". Blank lines
    # and lines starting with # are skipped. The expected name may be "none"
    # for an out-of-territory control.
    def self.prompts(text, known_names)
      text.each_line.with_index(1).filter_map do |line, lineno|
        line = line.chomp
        next if line.strip.empty? || line.start_with?("#")

        expected, prompt = line.split("\t", 2)
        raise ArgumentError, "line #{lineno}: expected '<skill>\\t<prompt>'" if prompt.to_s.strip.empty?
        unless expected == NONE || known_names.include?(expected)
          raise ArgumentError, "line #{lineno}: unknown skill #{expected.inspect}"
        end

        Prompt.new(expected: expected, text: prompt.strip)
      end
    end

    # Normalizes a raw model answer to a catalog name, "none", or nil when it
    # names nothing in the catalog (counted as a miss, reported as invalid).
    def self.parse_pick(answer, known_names)
      token = answer.to_s.strip.lines.first.to_s.strip.delete("`*\"'").sub(/\.\z/, "").downcase
      return NONE if token == NONE

      known_names.find { |n| n.downcase == token }
    end

    # picks: array of [Prompt, pick] where pick is a name, "none", or nil.
    # sibling = a different catalog skill was named.
    def self.score(picks)
      per = Hash.new { |h, k| h[k] = { total: 0, hit: 0, none: 0, sibling: 0, invalid: 0 } }
      picks.each do |prompt, pick|
        row = per[prompt.expected]
        row[:total] += 1
        if pick == prompt.expected then row[:hit] += 1
        elsif pick.nil? then row[:invalid] += 1
        elsif pick == NONE then row[:none] += 1
        else row[:sibling] += 1
        end
      end
      total = per.values.sum { |r| r[:total] }
      hits = per.values.sum { |r| r[:hit] }
      { per_skill: per.to_h, total: total, accuracy: total.zero? ? 0.0 : hits.fdiv(total) }
    end
  end
end
