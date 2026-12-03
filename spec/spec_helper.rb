# frozen_string_literal: true

require "fileutils"
require "simplecov"

SimpleCov.start do
  add_filter "/spec/"
  enable_coverage :branch
  # Each context runs in a child process: merge the share of every child.
  enable_for_subprocesses true
  minimum_coverage line: 100, branch: 100
end

# Start from an empty resultset: SimpleCov merges the results of the last
# ten minutes, and a previous run would cover for this one.
FileUtils.rm_f(File.join(SimpleCov.coverage_path, ".resultset.json"))

require "r_spec"
