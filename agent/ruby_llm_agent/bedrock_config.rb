# frozen_string_literal: true

require "aws-sdk-core"
require "ruby_llm"
require "securerandom"
require "time"

module RubyLLMAgent
  class InvalidPayload < StandardError; end

  class Agent
    DEFAULT_MODEL_ID = "jp.anthropic.claude-sonnet-4-6"

    def initialize(model_id: ENV.fetch("BEDROCK_MODEL_ID", DEFAULT_MODEL_ID))
      @model_id = model_id
      @configured = false
    end

    def invoke(payload)
      prompt = payload["prompt"]
      raise InvalidPayload, "payload.prompt must be a non-empty string" unless prompt.is_a?(String) && !prompt.strip.empty?

      # RubyLLMのグローバル設定は初回呼び出し時にだけ行う。
      configure_ruby_llm
      request_id = SecureRandom.uuid
      started_at = monotonic_milliseconds

      # Bedrock inference profileはRubyLLMのモデルレジストリ未登録の場合がある。
      chat = RubyLLM.chat(
        model: @model_id,
        provider: :bedrock,
        assume_model_exists: true
      )
      answer = chat.ask(prompt.strip)

      {
        response: answer.content,
        evidence: {
          requestId: request_id,
          provider: "bedrock",
          modelId: @model_id,
          rubyLlmVersion: RubyLLM::VERSION,
          durationMs: monotonic_milliseconds - started_at
        }
      }
    end

    private

    def configure_ruby_llm
      return if @configured

      RubyLLM.configure do |config|
        config.bedrock_region = ENV.fetch("AWS_REGION", "us-east-1")
        config.bedrock_api_base = ENV["BEDROCK_API_BASE"] if present?(ENV["BEDROCK_API_BASE"])

        # ruby_llm 1.16.0にはbedrock_credential_providerがないため、解決済み認証情報を渡す。
        credentials = resolve_aws_credentials
        config.bedrock_api_key = credentials.access_key_id
        config.bedrock_secret_key = credentials.secret_access_key
        config.bedrock_session_token = credentials.session_token
      end
      @configured = true
    end

    def resolve_aws_credentials
      # AgentCore Runtime上では実行ロール由来の一時認証情報がここで解決される。
      provider = Aws::CredentialProviderChain.new.resolve
      raise Aws::Errors::MissingCredentialsError, "unable to resolve AWS credentials" unless provider

      provider.credentials
    end

    def present?(value)
      value && !value.empty?
    end

    def monotonic_milliseconds
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) * 1000).round
    end
  end
end
