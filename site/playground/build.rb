#!/usr/bin/env ruby
# Builds the playground page: page.html with the spec's cases (docs/behaviour.md) and the
# help text (lib/help.txt) filled in, so the page quotes them as they are.
# site/prepare.sh runs it for the Pages site. To preview the page on its own:
#   ruby site/playground/build.rb [<output file> [<repo root>]]
# The defaults are site/playground/index.html and the repo this script is in.
require 'json'
Encoding.default_external = Encoding::UTF_8

here = __dir__
out_file = ARGV[0] || File.join(here, 'index.html')
root = ARGV[1] || File.expand_path('../..', here)

# Every table row whose first cell is an ID (NEW-3, RM-10a). The last cell is the
# ✓/✎/✚ mark, which the page doesn't need.
cases = {}
section = ''
headers = []
File.foreach(File.join(root, 'docs/behaviour.md')) do |line|
  section = line.sub(/^#+\s*/, '').strip if line =~ /^##+ /
  next unless line.start_with?('|')
  cells = line.strip.sub(/\A\|/, '').sub(/\|\z/, '').split('|').map(&:strip)
  if cells.first == 'ID'
    headers = cells[1..-2]
    next
  end
  next unless cells.first =~ /\A[A-Z]+-\d+[a-z]?\z/
  id = cells.shift
  cells.pop
  (cases[id] ||= []) << { section: section, cells: headers.zip(cells) }
end

data = { cases: cases, help: File.read(File.join(root, 'lib/help.txt')) }
json = JSON.generate(data).gsub('</', '<\/')
page = File.read(File.join(here, 'page.html')).sub('"__DATA__"') { json }
File.write(out_file, page)
puts "Wrote #{out_file} (#{cases.size} case IDs)"
