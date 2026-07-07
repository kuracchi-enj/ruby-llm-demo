# frozen_string_literal: true

require "rack/test"
require "rspec"
require_relative "ruby_llm_agent/app"

RSpec.describe RubyLLMAgent::App do
  include Rack::Test::Methods

  FakeAgent = Struct.new(:result) do
    def invoke(payload)
      result.merge(prompt: payload["prompt"])
    end
  end

  def app
    described_class.new(agent: FakeAgent.new({ response: "ok" }))
  end

  it "returns healthy ping" do
    get "/ping"

    expect(last_response.status).to eq(200)
    expect(JSON.parse(last_response.body)).to eq("status" => "Healthy")
  end

  it "invokes the agent" do
    post "/invocations", JSON.generate(prompt: "hello")

    expect(last_response.status).to eq(200)
    expect(JSON.parse(last_response.body)).to include(
      "response" => "ok",
      "prompt" => "hello",
    )
  end

  it "rejects invalid json" do
    post "/invocations", "{"

    expect(last_response.status).to eq(400)
  end
end
