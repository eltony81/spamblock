require "json"

module Spamblock
  # Thin wrapper over the `gh` CLI rather than a direct HTTPS/token client:
  # `gh` already handles auth (keyring-stored token), pagination (--paginate)
  # and rate-limit backoff, so shelling out to it is far less code than
  # reimplementing GitHub API auth in Crystal for a small script like this.
  class GhApiError < Exception
  end

  module GhApi
    extend self

    private def run(args : Array(String)) : String
      output = IO::Memory.new
      error = IO::Memory.new
      status = Process.run("gh", args, output: output, error: error)
      unless status.success?
        raise GhApiError.new("gh #{args.join(" ")} failed: #{error.to_s.strip}")
      end
      output.to_s
    end

    def authenticated_user : String
      run(["api", "user", "--jq", ".login"]).strip
    end

    # Logins of every follower of `user` (paginated automatically by `gh`).
    def followers(user : String) : Array(String)
      resp = run(["api", "users/#{user}/followers", "--paginate", "--jq", ".[].login"])
      resp.lines.map(&.strip).reject(&.empty?)
    end

    # A user's public bio, or nil if they don't have one / the lookup fails
    # (a single missing/deactivated account shouldn't abort the whole scan).
    def bio(user : String) : String?
      resp = run(["api", "users/#{user}", "--jq", ".bio // \"\""])
      text = resp.strip
      text.empty? ? nil : text
    rescue GhApiError
      nil
    end

    # Blocking removes the target from your followers/following lists and
    # prevents them from following/mentioning you again. Returns false
    # (rather than raising) on failure so a batch run can report partial
    # results instead of aborting on the first already-blocked/missing user.
    def block(user : String) : Bool
      status = Process.run("gh", ["api", "-X", "PUT", "user/blocks/#{user}", "--silent"])
      status.success?
    end

    # Non-fork repo names owned by `user` (forks aren't their own work, so
    # they don't count toward "does this account have any real projects").
    def own_repo_names(user : String) : Array(String)
      resp = run(["api", "users/#{user}/repos", "--paginate", "--jq", ".[] | select(.fork == false) | .name"])
      resp.lines.map(&.strip).reject(&.empty?)
    rescue GhApiError
      [] of String
    end

    # Total bytes of recognized source code in a repo, via the languages
    # endpoint (a hash of language => byte count). Used as a cheap proxy
    # for "how much is actually in here" without cloning or walking the
    # file tree — not an exact line count, but a repo with a handful of
    # trivial files will have a byte total in the low hundreds, same
    # order of magnitude as "about 10 lines".
    def language_bytes(owner : String, repo : String) : Int32
      resp = run(["api", "repos/#{owner}/#{repo}/languages"])
      JSON.parse(resp).as_h.values.sum(&.as_i)
    rescue GhApiError | JSON::ParseException
      0
    end
  end
end
