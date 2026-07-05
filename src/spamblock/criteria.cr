require "yaml"

module Spamblock
  # A follower is flagged when either signal fires:
  #
  # 1. Bio pattern — their bio contains any configured phrase
  #    (case-insensitive substring), e.g. "GIVE ME STARS TO MY
  #    REPOSITORIES...", "Follow Main @...". Near-zero false-positive risk:
  #    these phrases don't show up in a real bio by accident.
  #
  # 2. Trivial repos — they have at least one non-fork repo, but *every*
  #    one of them has fewer than `min_repo_bytes` bytes of recognized
  #    source code (via the languages API, a proxy for line count, not an
  #    exact one). Catches accounts padded with placeholder/empty repos to
  #    look active. Higher false-positive risk than (1) — a brand-new or
  #    experimental account could trip this legitimately — which is why
  #    `scan` always reports *which* signal fired instead of a bare yes/no,
  #    so a human reviews before `block` runs.
  class Criteria
    DEFAULT_PATH = File.join(__DIR__, "patterns.yml")
    DEFAULT_MIN_REPO_BYTES = 500

    getter bio_patterns : Array(String)
    getter min_repo_bytes : Int32

    def initialize(@bio_patterns : Array(String), @min_repo_bytes : Int32 = DEFAULT_MIN_REPO_BYTES)
    end

    def self.load(path : String = DEFAULT_PATH) : Criteria
      data = YAML.parse(File.read(path))
      patterns = (data["bio_patterns"]?.try(&.as_a) || [] of YAML::Any).map(&.as_s)
      min_bytes = data["min_repo_bytes"]?.try(&.as_i) || DEFAULT_MIN_REPO_BYTES
      new(patterns, min_bytes)
    end

    # nil bio (no bio set) never matches.
    def bio_match?(bio : String?) : Bool
      return false unless bio
      lower = bio.downcase
      @bio_patterns.any? { |p| lower.includes?(p.downcase) }
    end

    # `repo_byte_sizes` is the language-byte total for each of the
    # follower's non-fork repos. An account with zero non-fork repos is
    # *not* flagged here (no repos isn't the same claim as "only trivial
    # repos") — that's a deliberately separate, narrower signal than "no
    # activity at all".
    def trivial_repos?(repo_byte_sizes : Array(Int32)) : Bool
      return false if repo_byte_sizes.empty? || @min_repo_bytes <= 0
      repo_byte_sizes.all? { |b| b < @min_repo_bytes }
    end
  end
end
