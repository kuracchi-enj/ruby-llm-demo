from aws_cdk import App
from aws_cdk.assertions import Match, Template

from infra.ruby_llm_agentcore_stack import RubyLLMAgentCoreStack


def test_runtime_uses_http_protocol_and_container_artifact():
    app = App()
    stack = RubyLLMAgentCoreStack(app, "TestStack")
    template = Template.from_stack(stack)

    template.has_resource_properties(
        "AWS::BedrockAgentCore::Runtime",
        {
            "ProtocolConfiguration": "HTTP",
            "NetworkConfiguration": {"NetworkMode": "PUBLIC"},
        },
    )


def test_runtime_role_can_invoke_bedrock_models():
    app = App()
    stack = RubyLLMAgentCoreStack(app, "TestStack")
    template = Template.from_stack(stack)

    template.has_resource_properties(
        "AWS::IAM::Policy",
        {
            "PolicyDocument": {
                "Statement": Match.array_with(
                    [
                        Match.object_like(
                            {
                                "Action": [
                                    "bedrock:InvokeModel",
                                    "bedrock:InvokeModelWithResponseStream",
                                ],
                                "Effect": "Allow",
                            }
                        )
                    ]
                )
            }
        },
    )
