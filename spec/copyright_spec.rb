require 'spec_helper'

describe 'copyright notices' do
  let(:root) { File.expand_path('..', __dir__) }
  let(:latest_release_year) do
    File.read(File.join(root, 'CHANGELOG.md'))[/^## \[v[\d.]+\] (\d{4})-/, 1]
  end

  %w[README.md LICENSE].each do |file|
    it "runs #{file} through the year of the latest release" do
      notice = File.read(File.join(root, file))[/^Copyright .*/]
      expect(notice).to match(/\b2012-#{latest_release_year} Solomon White$/)
    end
  end
end
