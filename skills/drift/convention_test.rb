# frozen_string_literal: true

require "minitest"
require "open3"
require "pathname"

# Base class for drift guards (the Drift rule): source-scanning tests that go red when
# the old way of doing a job comes back. Each guard also checks that its scope,
# its exceptions and its canonical way still exist and that its pattern still
# catches the old way, so a guard fails once the feature it protects is gone and
# is deleted with it.
#
#   class LlmCallsTest < ConventionTest
#     guard "app code opens an LLM chat through Llm.chat",
#       scope: "app/**/*.rb",
#       allow: [ "app/models/llm.rb" ],
#       canonical: [ "app/models/llm.rb", /def self\.chat\b/ ],
#       forbidden: /RubyLLM\.chat\(/,
#       example: "response = RubyLLM.chat(model: MODEL)",
#       use: "Llm.chat(model:), which records what the call cost"
#   end
#
# In a Rails app it is an ActiveSupport::TestCase and reads the files under
# Rails.root; elsewhere it is a Minitest::Test and reads the current directory.
class ConventionTest < (defined?(ActiveSupport::TestCase) ? ActiveSupport::TestCase : Minitest::Test)
  ROOT = Pathname(defined?(Rails) ? Rails.root : Dir.pwd)
  GLOB_FLAGS = File::FNM_PATHNAME | File::FNM_EXTGLOB
  GLOB = /[*?{\[]/

  MESSAGES = {
    scope_gone: "No file matches %s: the feature this guard protects is gone. Delete the guard or the glob.",
    allow_unused: "allow: %s leaves out no file of the scope. Remove it.",
    allow_outside_scope: "allow: %s is not in the scope. Remove it.",
    allow_clean: "allow: %s holds nothing this guard forbids. Remove it.",
    canonical_gone: "The canonical way (%s) is gone: this guard protects nothing. Delete or rewrite it.",
    no_example: "The guard has no example of the old way it forbids.%s",
    example_missed: "The forbidden pattern misses its own example, so it catches nothing:\n%s"
  }.freeze

  # The files a guard reads: what git tracks, plus new files it does not ignore.
  # Build output and other ignored files never reach a guard.
  def self.source_files
    @@source_files ||= begin
      out, status = Open3.capture2("git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", chdir: ROOT.to_s)
      raise "git ls-files failed in #{ROOT}: guards read the files git knows" unless status.success?
      out.split("\0").select { |path| ROOT.join(path).file? }.sort.freeze
    end
  end
  @@source_files = nil

  # The source files that match any of the globs (Dir.glob syntax: **/, {a,b}).
  def self.files(*globs)
    globs = globs.flatten
    source_files.select { |path| globs.any? { |glob| File.fnmatch?(glob, path, GLOB_FLAGS) } }
  end

  # scope:     glob (or globs) of the files the rule covers; each must match a file
  # canonical: [glob, pattern] that must match somewhere: the right way exists
  # forbidden: pattern for the old way; every match is reported as path:line
  # example:   the old way as it was written (or a list of them): forbidden must match it
  # allow:     what the rule deliberately leaves out. A glob leaves out a part of the
  #            scope and must leave out some file; a path is one exception and must
  #            be in the scope and hold a match.
  # use:       what to write instead, shown in the failure
  def self.guard(rule, use:, **fields)
    name = "test_#{rule.gsub(/\s+/, "_")}"
    raise "#{name} is already defined in #{self}" if method_defined?(name)

    define_method(name) do
      problems, sites = ConventionTest.problems(**fields).partition { |kind, _| kind != :old_way }
      assert problems.empty?, problems.map { |kind, detail| format(MESSAGES.fetch(kind), detail) }.join("\n")
      assert sites.empty?, "#{rule}. Use #{use} instead of:\n#{sites.map { |_, site| "  #{site}" }.join("\n")}"
    end
  end

  # What is wrong with a guard, as [kind, detail] pairs; none means it holds.
  # Each site of the old way is one [:old_way, "path:line"].
  def self.problems(scope:, canonical:, forbidden:, example:, allow: [])
    found = []

    Array(scope).each { |glob| found << [ :scope_gone, glob ] if files(glob).empty? }
    scanned = files(scope)

    left_out, exceptions = Array(allow).partition { |entry| entry.match?(GLOB) }
    left_out.each { |glob| found << [ :allow_unused, glob ] unless scanned.intersect?(files(glob)) }
    scanned -= files(left_out)
    exceptions.each do |path|
      if !scanned.include?(path)
        found << [ :allow_outside_scope, path ]
      elsif !ROOT.join(path).read.match?(forbidden)
        found << [ :allow_clean, path ]
      end
    end
    scanned -= exceptions

    canonical_glob, canonical_pattern = canonical
    unless files(canonical_glob).any? { |path| ROOT.join(path).read.match?(canonical_pattern) }
      found << [ :canonical_gone, "#{canonical_pattern.inspect} in #{canonical_glob}" ]
    end

    examples = Array(example)
    found << [ :no_example, nil ] if examples.empty?
    examples.each { |old_way| found << [ :example_missed, old_way ] unless old_way.match?(forbidden) }

    scanned.each { |path| sites(path, forbidden).each { |site| found << [ :old_way, site ] } }
    found
  end

  # Every match of the pattern in the file, as path:line of the match's start.
  def self.sites(path, pattern)
    source = ROOT.join(path).read
    source.to_enum(:scan, pattern).map do
      "#{path}:#{source[0...Regexp.last_match.begin(0)].count("\n") + 1}"
    end
  end
end
