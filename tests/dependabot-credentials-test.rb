require 'minitest/autorun'
require 'open3'
require 'yaml'

class DependabotCredentialsTest < Minitest::Test
  def workflow(name)
    YAML.load_file(File.join(__dir__, '..', '.github', 'workflows', name))
  end

  def test_token_paths_and_permissions
    %w[auto-merge.yml update-dependabot-branches.yml].each do |name|
      job = workflow(name)['jobs'].values.first
      client = job['steps'].find { |step| step['id'] == 'app-token-client' }
      legacy = job['steps'].find { |step| step['id'] == 'app-token-legacy' }

      assert_includes client['if'], "inputs.github_app_client_id != ''"
      assert_includes legacy['if'], "inputs.github_app_client_id == ''"
      assert_equal '${{ inputs.github_app_client_id }}', client['with']['client-id']
      assert_equal '${{ inputs.github_app_id }}', legacy['with']['app-id']
      refute client['with'].key?('app-id')
      refute legacy['with'].key?('client-id')
      assert_equal client['uses'], legacy['uses']
      assert_equal client['with'].reject { |key, _| key == 'client-id' },
                   legacy['with'].reject { |key, _| key == 'app-id' }
      assert_includes job['steps'].to_s, 'steps.app-token-client.outputs.token || steps.app-token-legacy.outputs.token'
    end
  end

  def test_updater_validation_with_placeholder_credentials
    steps = workflow('update-dependabot-branches.yml')['jobs']['update-branches']['steps']
    validation = steps.find { |step| step['name'] == 'Validate credentials' }['run']
    [
      ['client', '', 'key', true],
      ['', '123', 'key', true],
      ['client', '123', 'key', true],
      ['', '', 'key', false],
      ['client', '', '', false],
      ['', '123', '', false]
    ].each do |client, id, key, expected|
      _, _, status = Open3.capture3({ 'APP_CLIENT_ID' => client, 'APP_ID' => id, 'APP_KEY' => key }, 'bash', '-c', validation)
      assert_equal expected, status.success?, "client=#{client.inspect}, id=#{id.inspect}, key present=#{!key.empty?}"
    end
  end
end
