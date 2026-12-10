# frozen_string_literal: true

require "json"
require "open3"
require "optparse"
require "shellwords"

# jj and git store commit messages as UTF-8, but a hook's environment may not
# set a UTF-8 locale
Encoding.default_external = Encoding::UTF_8

class Abort < StandardError; end

WIDTH = 72

Commit = Data.define(:change_id, :description, :divergent, :immutable) do
  def short_id = change_id[0, 8]
end

COMMIT_TEMPLATE = <<~'JJ'.delete("\n")
  "{" ++
  "\"change_id\":" ++ json(change_id) ++
  ",\"description\":" ++ json(description) ++
  ",\"divergent\":" ++ json(divergent) ++
  ",\"immutable\":" ++ json(immutable) ++
  "}\n"
JJ

FENCE = /\A\s*(`{3,}|~{3,})/
QUOTE = /\A(\s*)> ?(.*)\z/
LIST_ITEM = /\A(\s*)([-*+]|\d+[.)])(\s+)(.*)\z/
VERBATIM = [
  /\A\s*\[[^\]]+\]:\s/, # footnote definition
  /\A\s*\[![A-Z]+\]\s*\z/, # callout, as in `> [!NOTE]`
  /\A\s*#+\s/, # heading
  /\A\s*\|/ # table row
].freeze
TRAILER = /\A[A-Za-z][\w-]*: \S/
WORD_OR_CODE_SPAN = /(?:`[^`]*`|[^\s`]+|`)+/

def run(*cmd, stdin_data: nil)
  out, err, status = Open3.capture3(*cmd, stdin_data: stdin_data)
  raise Abort, "`#{cmd.shelljoin[0, 80]}` failed:\n#{err}" unless status.success?

  out
end

def jj(*args, **opts) = run("jj", "--no-pager", "--color=never", *args, **opts)

def load_commits(revset, at_op: nil)
  args = at_op ? ["--at-op", at_op] : []
  jj(*args, "log", "--no-graph", "-r", revset, "-T", COMMIT_TEMPLATE)
    .lines
    .map { |line| Commit.new(**JSON.parse(line, symbolize_names: true)) }
end

def indent_width(line)
  line[/\A[ \t]*/].each_char.reduce(0) { |col, c| c == "\t" ? (col / 4 + 1) * 4 : col + 1 }
end

def fill(first_prefix, rest_prefix, text, width)
  lines = []
  text.scan(WORD_OR_CODE_SPAN).each do |word|
    if lines.empty?
      lines << first_prefix + word
    elsif lines.last.length + 1 + word.length <= width
      lines.last << " " << word
    else
      lines << rest_prefix + word
    end
  end
  lines.empty? ? [first_prefix.rstrip] : lines
end

# After a blank line, any line indented 4 columns further than the paragraph or
# item above it is literal code. That indent is measured from the paragraph or
# item's first line, because wrapping reindents the lines after it.
def wrap_lines(lines, width)
  out = []
  block = nil
  fence = nil
  code_min = nil
  prev_blank = true
  last_indent = 0

  flush = lambda do
    out.concat(fill(*block, width)) if block
    block = nil
  end

  i = 0
  while i < lines.length
    line = lines[i]
    i += 1
    indent = indent_width(line)
    blank = line.strip.empty?

    if fence
      out << line
      fence = nil if line.strip.start_with?(fence)
      next
    end

    if code_min && (blank || indent >= code_min)
      out << line
      prev_blank = blank
      next
    end
    code_min = nil

    if blank
      flush.call
      out << ""
      prev_blank = true
      next
    end

    if prev_blank && indent >= last_indent + 4
      flush.call
      code_min = last_indent + 4
      out << line
    elsif (m = line.match(FENCE))
      flush.call
      fence = m[1]
      out << line
    elsif (m = line.match(QUOTE))
      flush.call
      prefix = "#{m[1]}> "
      quoted = [m[2]]
      while i < lines.length && lines[i].match?(QUOTE)
        quoted << lines[i][QUOTE, 2]
        i += 1
      end
      wrap_lines(quoted, width - prefix.length).each { |l| out << (prefix + l).rstrip }
    elsif VERBATIM.any? { |re| line.match?(re) }
      flush.call
      out << line
    elsif (m = line.match(LIST_ITEM))
      flush.call
      first_prefix = m[1] + m[2] + m[3]
      block = [first_prefix, m[1] + " " * (m[2].length + m[3].length), m[4]]
    elsif block && !prev_blank
      block[2] += " #{line.strip}"
      prev_blank = false
      next
    else
      flush.call
      prefix = line[/\A[ \t]*/]
      block = [prefix, prefix, line.strip]
    end

    prev_blank = false
    last_indent = indent
  end

  flush.call
  out
end

def wrap_message(text)
  return text if text.strip.empty?

  subject, *body = text.chomp.split("\n", -1)
  warn "commit-wrap: subject is #{subject.length} characters, over #{WIDTH}: #{subject}" if subject.length > WIDTH

  last_paragraph = body.rindex { |l| l.strip.empty? }.then { |b| b ? b + 1 : body.length }
  trailers = body.drop(last_paragraph)
  trailers = [] unless trailers.any? && trailers.all? { |l| l.match?(TRAILER) }
  body = body.take(body.length - trailers.length)

  [subject, *wrap_lines(body, WIDTH), *trailers].join("\n") + "\n"
end

def rewrap_jj!(commits)
  commits.each do |c|
    next if c.description.strip.empty?

    wrapped = wrap_message(c.description)
    next if wrapped == c.description

    if c.immutable || c.divergent
      warn "commit-wrap: skipping #{c.short_id}, which is #{c.immutable ? 'immutable' : 'divergent'}"
      next
    end

    jj("describe", "-r", c.change_id, "--stdin", stdin_data: wrapped)
    puts "Rewrapped #{c.short_id}"
  end
end

def main_jj(argv)
  revsets = []
  since = nil

  OptionParser.new do |o|
    o.banner = "usage: commit-wrap jj [-r REVSET]... | --since OP"
    o.on("-r", "--revisions REVSET", "Rewrap these revisions' descriptions (default: @)") { |r| revsets << r }
    o.on("--since OP", "Rewrap the descriptions that changed after operation OP") { |op| since = op }
  end.parse!(argv)
  raise Abort, "unexpected arguments: #{argv.shelljoin}" unless argv.empty?

  if since
    before = load_commits("mutable()", at_op: since).to_h { |c| [c.change_id, c.description] }
    rewrap_jj!(load_commits("mutable()").reject { |c| before[c.change_id] == c.description })
  else
    rewrap_jj!(load_commits(revsets.empty? ? "@" : revsets.join(" | ")))
  end
end

# Amending under jj would fight its working-copy snapshots
def main_git(argv)
  raise Abort, "usage: commit-wrap git" unless argv.empty?

  top = run("git", "rev-parse", "--show-toplevel").strip
  raise Abort, "#{top} is a jj repo; use `commit-wrap jj` instead" if File.directory?(File.join(top, ".jj"))

  message = run("git", "cat-file", "commit", "HEAD").split("\n\n", 2)[1].to_s
  wrapped = wrap_message(message)
  return if wrapped == message

  run("git", "commit", "--amend", "--only", "--allow-empty", "--no-verify", "--cleanup=verbatim", "-F", "-",
      stdin_data: wrapped)
  puts "Rewrapped HEAD"
end

def main(argv)
  case argv.first
  when "jj" then main_jj(argv.drop(1))
  when "git" then main_git(argv.drop(1))
  when "-h", "--help"
    puts "usage: commit-wrap [FILE...] | commit-wrap jj [-r REVSET]... | --since OP | commit-wrap git"
  when nil then print wrap_message($stdin.read)
  else argv.each { |path| File.write(path, wrap_message(File.read(path))) }
  end
end

begin
  main(ARGV)
rescue Abort, OptionParser::ParseError, SystemCallError => e
  warn "commit-wrap: #{e.message}"
  exit 1
end
