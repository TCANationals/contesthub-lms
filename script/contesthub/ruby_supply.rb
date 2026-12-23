# frozen_string_literal: true

# Offline: ruby script/contesthub/ruby_supply.rb verify [MIRROR]
require "bundler"
require "fileutils"
require "tmpdir"

command, mirror = ARGV
abort "Expected verify or prepare [MIRROR]" unless %w[verify prepare].include?(command)
root = Pathname(mirror || "vendor/contesthub/ruby").realpath
lock = Bundler::LockfileParser.new(File.read("Gemfile.lock"))
registry = lock.sources.grep(Bundler::Source::Rubygems)
abort "Unexpected registry" unless registry.flat_map(&:remotes).map(&:to_s) == ["https://rubygems.org/"]
git = lock.sources.grep(Bundler::Source::Git).to_h { |source| [source.uri, source] }
stackprof = git.delete("https://github.com/instructure/stackprof.git")
abort "Unexpected Git sources" unless stackprof && git.keys == ["https://github.com/binarylogic/authlogic.git"]
revision = stackprof.revision
pack = "stackprof-#{revision[0, 12]}.pack"
files = root.join("SHA256SUMS").each_line.map { |line| line.chomp.split("  ", 2).last }
abort "Mirror does not match Gemfile.lock" unless files.grep(%r{\Aarchives/}) == ["archives/#{pack}"]
system("sha256sum", "--strict", "--check", "--quiet", "SHA256SUMS", chdir: root, exception: true)

Dir.mktmpdir do |tmp|
  cache = command == "prepare" ? Bundler.app_cache : Pathname(tmp)
  FileUtils.mkdir_p(cache) if command == "prepare"
  dir = cache / stackprof.app_cache_dirname
  system("git", "init", "-q", dir.to_s, exception: true)
  (dir / ".git/shallow").write("#{revision}\n")
  system("git", "index-pack", "--stdin", in: (root / "archives" / pack).to_s, chdir: dir, exception: true)
  system("git", "checkout", "-q", "--detach", revision, chdir: dir, exception: true)
  next if command == "verify"

  # As in bundle cache, evaluate git ls-files before dropping the Git index.
  gemspec = dir / "stackprof.gemspec"
  gemspec.write(Bundler.load_gemspec(gemspec).to_ruby)
  FileUtils.remove_entry(dir / ".git")
end
