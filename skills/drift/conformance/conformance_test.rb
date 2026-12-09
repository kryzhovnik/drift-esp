# frozen_string_literal: true

# Runs cases.json against the Minitest base class: ruby conformance_test.rb
# A port to another test runner gets a runner like this one (README.md, "Porting").

require "fileutils"
require "json"
require "tmpdir"
require "minitest/autorun"

HERE = __dir__
REPO = Dir.mktmpdir("drift-esp-conformance")
FileUtils.cp_r(File.join(HERE, "fixture", "."), REPO)
system("git", "init", "--quiet", REPO, exception: true)
FileUtils.mkdir_p(File.join(REPO, "skipped"))
File.write(File.join(REPO, "skipped", "copy.rb"), "RubyLLM.chat(model: \"copy\")\n")
Minitest.after_run { FileUtils.rm_rf(REPO) }

Dir.chdir(REPO) { require_relative "../convention_test" }

class ConformanceTest < Minitest::Test
  def self.pattern(spec)
    return Regexp.new(spec) if spec.is_a?(String)

    Regexp.new(spec.fetch("source"), spec.fetch("flags", "").include?("s") ? Regexp::MULTILINE : 0)
  end

  JSON.parse(File.read(File.join(HERE, "cases.json"))).each do |c|
    define_method("test_#{c.fetch("name").gsub(/\W+/, "_")}") do
      guard = c.fetch("guard")
      canonical_glob, canonical_pattern = guard.fetch("canonical")
      found = ConventionTest.problems(
        scope: guard.fetch("scope"),
        allow: guard.fetch("allow", []),
        canonical: [ canonical_glob, self.class.pattern(canonical_pattern) ],
        forbidden: self.class.pattern(guard.fetch("forbidden")),
        example: guard.fetch("example")
      )
      sites, problems = found.partition { |kind, _| kind == :old_way }

      assert_equal c.fetch("problems").sort, problems.map { |kind, _| kind.to_s }.sort, c.fetch("why")
      assert_equal c.fetch("old_way").sort, sites.map { |_, site| site }.sort, c.fetch("why")
    end
  end
end

class GuardDeclarationTest < Minitest::Test
  RULE = "app code opens an LLM chat through Llm.chat"
  FIELDS = {
    scope: "app/**/*.rb",
    canonical: [ "app/models/llm.rb", /def self\.chat\b/ ],
    forbidden: /RubyLLM\.chat\(/,
    example: "response = RubyLLM.chat(model: MODEL)",
    use: "Llm.chat(model:)"
  }.freeze

  def test_a_red_guard_names_the_rule_what_to_use_and_every_site
    guards = Class.new(ConventionTest) { guard RULE, allow: [ "app/models/llm.rb" ], **FIELDS }
    Minitest::Runnable.runnables.delete(guards)

    failure = guards.new(guards.runnable_methods.first).run.failures.first

    assert_includes failure.message, "#{RULE}. Use Llm.chat(model:) instead of:"
    assert_includes failure.message, "  app/models/translator.rb:3"
  end

  def test_a_red_guard_lists_every_problem_of_its_own
    guards = Class.new(ConventionTest) { guard RULE, allow: [ "lib/**/*.rb", "app/models/summary.rb" ], **FIELDS }
    Minitest::Runnable.runnables.delete(guards)

    failure = guards.new(guards.runnable_methods.first).run.failures.first

    assert_includes failure.message, "allow: lib/**/*.rb leaves out no file of the scope"
    assert_includes failure.message, "allow: app/models/summary.rb holds nothing this guard forbids"
  end

  def test_a_rule_is_declared_once
    guards = Class.new(ConventionTest) { guard RULE, allow: [ "app/models/llm.rb" ], **FIELDS }
    Minitest::Runnable.runnables.delete(guards)

    assert_raises(RuntimeError) { guards.guard RULE, **FIELDS }
  end
end
