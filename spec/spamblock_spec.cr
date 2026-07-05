require "./spec_helper"

module Spamblock
  describe Criteria do
    describe "#bio_match?" do
      it "matches a bio containing a configured pattern, case-insensitively" do
        c = Criteria.new(["give me stars", "follow main"])
        c.bio_match?("GIVE ME STARS TO MY REPOSITORIES AND BACK TO YOUR REPOSITORIES 🥇").should be_true
        c.bio_match?("please Follow Main @SomeAccount").should be_true
      end

      it "does not match an unrelated bio" do
        c = Criteria.new(["give me stars", "follow main"])
        c.bio_match?("Astrologist, Psychologist, Developer.").should be_false
        c.bio_match?("product | Claude Code very active user").should be_false
      end

      it "does not match a nil bio" do
        c = Criteria.new(["give me stars"])
        c.bio_match?(nil).should be_false
      end

      it "does not match with an empty pattern list" do
        c = Criteria.new([] of String)
        c.bio_match?("anything at all").should be_false
      end
    end

    describe "#trivial_repos?" do
      it "flags an account whose non-fork repos are all under the byte threshold" do
        c = Criteria.new([] of String, min_repo_bytes: 500)
        c.trivial_repos?([10, 50, 200]).should be_true
      end

      it "does not flag an account with at least one substantial repo" do
        c = Criteria.new([] of String, min_repo_bytes: 500)
        c.trivial_repos?([10, 5000, 50]).should be_false
      end

      it "does not flag an account with zero repos (no repos != only trivial repos)" do
        c = Criteria.new([] of String, min_repo_bytes: 500)
        c.trivial_repos?([] of Int32).should be_false
      end

      it "is disabled entirely when min_repo_bytes is 0" do
        c = Criteria.new([] of String, min_repo_bytes: 0)
        c.trivial_repos?([1, 2, 3]).should be_false
      end
    end

    describe ".load" do
      it "loads bio patterns and the repo-byte threshold from a YAML file" do
        path = File.tempname("spamblock_patterns", ".yml")
        File.write(path, <<-YAML)
          bio_patterns:
            - "spam phrase one"
            - "spam phrase two"
          min_repo_bytes: 42
          YAML
        begin
          c = Criteria.load(path)
          c.bio_patterns.should eq(["spam phrase one", "spam phrase two"])
          c.min_repo_bytes.should eq(42)
          c.bio_match?("this has spam phrase two in it").should be_true
        ensure
          File.delete(path)
        end
      end

      it "loads the bundled default patterns file" do
        c = Criteria.load
        c.bio_patterns.should_not be_empty
        c.min_repo_bytes.should be > 0
        c.bio_match?("GIVE ME STARS TO MY REPOSITORIES").should be_true
      end
    end
  end

  describe Report do
    it "reports no matches plainly" do
      c = Criteria.new(["give me stars"])
      md = Report.render("eltony81", c, [] of ReportEntry, true)
      md.should contain("No matches")
      md.should contain("eltony81")
    end

    it "lists each match with its reasons, no block status in dry-run mode" do
      c = Criteria.new(["give me stars"])
      entries = [ReportEntry.new("spammer1", ["bio: GIVE ME STARS"])]
      md = Report.render("eltony81", c, entries, true)
      md.should contain("spammer1")
      md.should contain("bio: GIVE ME STARS")
      md.should_not contain("blocked")
    end

    it "includes block status per entry when not a dry run" do
      c = Criteria.new(["give me stars"])
      entries = [
        ReportEntry.new("spammer1", ["bio: GIVE ME STARS"], blocked: true),
        ReportEntry.new("spammer2", ["3 repo(s), all under 500 bytes of code"], blocked: false),
      ]
      md = Report.render("eltony81", c, entries, false)
      md.should contain("✅ blocked")
      md.should contain("❌ failed to block")
    end
  end
end
