# frozen_string_literal: true

require "json"
require "logger"
require "rack"
require_relative "bedrock_config"

# AgentCore上ではログがCloudWatchへ転送されるため、バッファリングを避ける。
$stdout.sync = true
$stderr.sync = true

module RubyLLMAgent
  class App
    def initialize(agent: Agent.new, logger: Logger.new($stdout))
      @agent = agent
      @logger = logger
    end

    def call(env)
      request = Rack::Request.new(env)

      # AgentCore RuntimeのHTTP契約で必要なエンドポイントだけを実装する。
      case [request.request_method, request.path_info]
      when ["GET", "/ping"], ["POST", "/ping"]
        json_response(200, status: "Healthy")
      when ["POST", "/invocations"]
        invoke(request)
      else
        json_response(404, error: "not_found")
      end
    end

    private

    def invoke(request)
      payload = parse_json(request.body.read)
      @logger.info("agent_invocation_started")
      response = @agent.invoke(payload)
      @logger.info("agent_invocation_completed")
      json_response(200, response)
    rescue InvalidPayload => e
      json_response(400, error: e.message)
    rescue StandardError => e
      @logger.error(
        "agent_invocation_failed class=#{e.class} message=#{e.message} " \
        "backtrace=#{Array(e.backtrace).first(5).join(" | ")}"
      )
      # 原因切り分け時だけ、AgentCoreに500で丸められないよう200で例外内容を返す。
      status = ENV["DEBUG_RESPONSE_ERRORS"] == "1" ? 200 : 500
      json_response(status, error: "agent_invocation_failed", errorClass: e.class.name, detail: e.message)
    end

    def parse_json(raw_body)
      raise InvalidPayload, "request body must not be empty" if raw_body.nil? || raw_body.empty?

      JSON.parse(raw_body)
    rescue JSON::ParserError
      raise InvalidPayload, "request body must be valid JSON"
    end

    def json_response(status, body)
      [status, { "content-type" => "application/json" }, [JSON.generate(body)]]
    end
  end
end
