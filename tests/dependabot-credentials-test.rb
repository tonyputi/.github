require 'minitest/autorun'
require 'open3'
require 'yaml'

class DependabotCredentialsTest < Minitest::Test
  def workflow(name)
    YAML.load_file(File.join(__dir__, '..', '.github', 'workflows', name))
  end

  def test_client_id_only_and_token_permissions
    %w[auto-merge.yml update-dependabot-branches.yml].each do |name|
      reusable = workflow(name)
      inputs = (reusable['on'] || reusable[true])['workflow_call']['inputs']
      assert_equal ['github_app_client_id'], inputs.keys
      assert_equal true, inputs['github_app_client_id']['required']

      steps = reusable['jobs'].values.first['steps']
      tokens = steps.select { |step| step['uses'].to_s.start_with?('actions/create-github-app-token@') }
      assert_equal 1, tokens.size
      options = tokens.first['with']
      assert_equal '${{ inputs.github_app_client_id }}', options['client-id']
      refute options.key?('app-id')
      permissions = { 'permission-contents' => 'write', 'permission-pull-requests' => 'write' }
      if name == 'update-dependabot-branches.yml'
        permissions.merge!('permission-checks' => 'read', 'permission-statuses' => 'read')
      end
      assert_equal permissions, options.select { |key, _| key.start_with?('permission-') }
      assert_includes steps.to_s, 'steps.app-token.outputs.token'
    end
  end

  def test_updater_validation_with_placeholder_credentials
    steps = workflow('update-dependabot-branches.yml')['jobs']['update-branches']['steps']
    validation = steps.find { |step| step['name'] == 'Validate credentials' }['run']
    [
      ['client', 'key', true],
      ['', 'key', false],
      ['client', '', false]
    ].each do |client, key, expected|
      _, _, status = Open3.capture3({ 'APP_CLIENT_ID' => client, 'APP_ID' => '123', 'APP_KEY' => key }, 'bash', '-c', validation)
      assert_equal expected, status.success?, "client=#{client.inspect}, key present=#{!key.empty?}"
    end
  end
end
