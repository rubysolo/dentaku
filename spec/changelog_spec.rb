require 'spec_helper'

describe 'CHANGELOG.md' do
  let(:changelog) { File.read(File.expand_path('../CHANGELOG.md', __dir__)) }
  let(:versions) { changelog.scan(/^## \[(v[\d.]+)\]/).flatten }
  let(:links) { changelog.scan(/^\[([^\]]+)\]:\s+(\S+)/).to_h }
  let(:compare) { 'https://github.com/rubysolo/dentaku/compare' }

  it 'links each release heading to a compare against the release before it' do
    versions.each_cons(2) do |version, previous|
      expect(links[version]).to eq("#{compare}/#{previous}...#{version}"), "link for #{version}"
    end
  end

  it 'links the unreleased heading to a compare from the latest release' do
    expect(changelog.match?(/^## \[UNRELEASED\]$/)).to be(true), "missing ## [UNRELEASED] heading"
    expect(links['UNRELEASED']).to eq("#{compare}/#{versions.first}...HEAD")
  end
end
