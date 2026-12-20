# typed: false
# frozen_string_literal: true

require "rake/testtask"
require "bundler/gem_tasks"
require "etc"
require "open3"

namespace :test do
  Rake::TestTask.new(:library) do |t|
    t.test_files = FileList["test/**/*_test.rb"].exclude("test/rest/**/*.rb")
  end

  # Each API version runs in its own process, several at a time, so the
  # versions don't slow each other down and the whole run finishes sooner.
  desc "Run the REST resource tests (API_VERSION=2025_10 runs one version)"
  task :rest_wrappers do
    groups = Dir["test/rest/20*/"].sort.map { |dir| Dir["#{dir}*.rb"].sort }
    groups << Dir["test/rest/*.rb"].sort
    groups.select! { |files| files.first.include?("/#{ENV.fetch("API_VERSION")}/") } if ENV.key?("API_VERSION")

    queue = Queue.new
    groups.each { |files| queue << files }
    queue.close
    failed = []

    Array.new(Etc.nprocessors) do
      Thread.new do
        while (files = queue.pop)
          output, status = Open3.capture2e(
            RbConfig.ruby, "-Ilib", "-Itest", *files.map { |file| "-r#{File.expand_path(file)}" },
            "-e", "", "--", *ENV.fetch("TESTOPTS", "").split
          )
          $stdout.puts("== #{File.dirname(files.first)}", output)
          failed << File.dirname(files.first) unless status.success?
        end
      end
    end.each(&:join)

    abort("REST tests failed in: #{failed.sort.join(", ")}") unless failed.empty?
  end
end

task test: ["test:library"]
