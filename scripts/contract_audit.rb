#!/usr/bin/env ruby

require "yaml"
require "optparse"
require "open3"

HTTP_METHODS = %w[get put post delete patch head options trace].freeze

options = { contracts: "contracts", repo: "." }

OptionParser.new do |opts|
  opts.on("--contracts DIR") { |value| options[:contracts] = value }
  opts.on("--repo DIR") { |value| options[:repo] = value }
  opts.on("--base REF") { |value| options[:base] = value }
end.parse!

repo = File.expand_path(options[:repo])
contracts = File.expand_path(options[:contracts], repo)

failures = []
notes = []

spec = YAML.safe_load(File.read(File.join(contracts, "openapi.yaml"), encoding: "UTF-8"), aliases: true)
spec_version = spec.dig("info", "version").to_s
paths = spec.fetch("paths", {})
operations = paths.flat_map do |path, item|
  item.map do |method, operation|
    next unless HTTP_METHODS.include?(method.to_s.downcase)

    ["#{method.to_s.upcase} #{path}", operation]
  end.compact
end
schemas = spec.dig("components", "schemas")&.keys&.sort || []

changelog = File.read(File.join(contracts, "CHANGELOG.md"), encoding: "UTF-8")
status = File.read(File.join(contracts, "implementation-status.md"), encoding: "UTF-8")
gap_report = File.read(File.join(contracts, "gap-report.md"), encoding: "UTF-8")
contracts_readme = File.read(File.join(contracts, "README.md"), encoding: "UTF-8")

version_sources = {
  "contracts/CHANGELOG.md" => changelog[/^##\s+v?(\d+\.\d+\.\d+)/, 1],
  "contracts/implementation-status.md" => status[/Implemented contract version:\s*\*\*v?(\d+\.\d+\.\d+)/, 1],
  "contracts/implementation-status.md title" => status[/Implementation Status . API Contract v(\d+\.\d+\.\d+)/, 1],
  "contracts/gap-report.md" => gap_report[/^Contract:\s*`contracts\/openapi\.yaml`\s+v(\d+\.\d+\.\d+)/, 1],
  "contracts/gap-report.md title" => gap_report[/Gap Report . API Contract v(\d+\.\d+\.\d+)/, 1],
  "contracts/README.md" => contracts_readme[/implemented contract version is \*\*v?(\d+\.\d+\.\d+)/, 1]
}

version_sources.each do |source, value|
  next if value == spec_version

  failures << "#{source} reports contract version #{value.inspect}, but contracts/openapi.yaml is #{spec_version}"
end

sections = status.split(/^## /)
endpoint_section = sections.find { |section| section.start_with?("Endpoints") } || ""
schema_section = sections.find { |section| section.start_with?("Schemas") } || ""

def status_rows(section)
  section.each_line.map do |line|
    match = line.match(/^\|\s*`([^`]+)`\s*\|\s*([A-Z_]+)\s*\|/)
    match && [match[1], match[2]]
  end.compact
end

endpoint_rows = status_rows(endpoint_section)
schema_rows = status_rows(schema_section)

operations.each do |operation, _|
  failures << "contracts/implementation-status.md has no IMPLEMENTED row for #{operation}" unless endpoint_rows.include?([operation, "IMPLEMENTED"])
end

schemas.each do |name|
  failures << "contracts/implementation-status.md has no IMPLEMENTED row for schema #{name}" unless schema_rows.include?([name, "IMPLEMENTED"])
end

(endpoint_rows + schema_rows).each do |item, state|
  next if state == "IMPLEMENTED"

  failures << "contracts/implementation-status.md reports #{item} as #{state}; the contract audit must be complete before merging"
end

operations.each do |operation, _|
  path = operation.split(" ", 2).last
  failures << "contracts/gap-report.md does not cover #{path}" unless gap_report.include?(path)
end

schemas.each do |name|
  failures << "contracts/gap-report.md does not cover schema #{name}" unless gap_report.include?(name)
end

scope = gap_report.match(/Scope:\s+all\s+(\d+)\s+operations,\s+(\d+)\s+component schemas/)&.captures

if scope.nil?
  failures << "contracts/gap-report.md has no operation and schema scope line"
else
  failures << "contracts/gap-report.md scope says #{scope[0]} operations, but the contract defines #{operations.size}" unless scope[0].to_i == operations.size
  failures << "contracts/gap-report.md scope says #{scope[1]} component schemas, but the contract defines #{schemas.size}" unless scope[1].to_i == schemas.size
end

if options[:base]
  base = options[:base]
  changed, status_code = Open3.capture2("git", "-C", repo, "diff", "--name-only", "#{base}..HEAD")

  if status_code.success?
    changed_files = changed.lines.map(&:strip)
    spec_path = File.join(options[:contracts], "openapi.yaml")

    if changed_files.include?(spec_path)
      %w[gap-report.md implementation-status.md].each do |name|
        required = File.join(options[:contracts], name)
        failures << "#{required} must change in the same branch as #{spec_path}" unless changed_files.include?(required)
      end
    else
      notes << "#{spec_path} is unchanged since #{base}; the change-coupled audit check does not apply"
    end
  else
    failures << "cannot compare against base #{base}"
  end
end

if failures.empty?
  puts "contract audit passed: v#{spec_version}, #{operations.size} operations, #{schemas.size} component schemas"
  notes.each { |note| puts "note: #{note}" }
  exit 0
end

failures.each { |failure| warn "FAIL: #{failure}" }
warn "#{failures.size} contract audit failure(s)"
exit 1
