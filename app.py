#!/usr/bin/env python3
import os

import aws_cdk as cdk

from infra.ruby_llm_agentcore_stack import RubyLLMAgentCoreStack


app = cdk.App()

RubyLLMAgentCoreStack(
    app,
    "RubyLLMAgentCoreStack",
    env=cdk.Environment(
        account=os.environ.get("CDK_DEFAULT_ACCOUNT"),
        region=os.environ.get("CDK_DEFAULT_REGION", "us-east-1"),
    ),
)

app.synth()
