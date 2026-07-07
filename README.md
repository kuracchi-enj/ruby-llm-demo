# RubyLLM on Amazon Bedrock AgentCore Runtime

RubyLLMをAmazon Bedrock AgentCore RuntimeのHTTPコンテナとして動かす検証プロジェクト。

RailsやSinatraは使わない。AgentCore RuntimeのHTTPプロトコル契約に合わせて、Rack/WEBrickで`/invocations`と`/ping`を提供する。

## Status

ap-northeast-1でデプロイし、AgentCore Runtime経由でRubyLLMからAmazon BedrockのClaude Sonnet 4.6を呼び出せるところまで確認済み。

確認済みのリクエスト形式:

```json
{"prompt": "こんにちは！"}
```

確認済みのレスポンス例:

```json
{
  "response": "こんにちは！...",
  "evidence": {
    "provider": "bedrock",
    "modelId": "jp.anthropic.claude-sonnet-4-6",
    "rubyLlmVersion": "1.16.0"
  }
}
```

## Architecture

```mermaid
flowchart LR
  Client["InvokeAgentRuntime"] --> Runtime["AgentCore Runtime"]
  Runtime --> Container["Ruby / Rack / WEBrick"]
  Container --> RubyLLM["RubyLLM"]
  RubyLLM --> Bedrock["Amazon Bedrock"]
```

## Why This Shape

AgentCore Runtimeは任意フレームワーク、任意モデルに対応している。公式Python SDKはStrandsやLangGraph向けに便利だが、Python以外ではAWS SDKまたはコンテナのHTTP契約に合わせる必要がある。

このプロジェクトでは、既存のPython/Strandsデモと同じくCDKで`AWS::BedrockAgentCore::Runtime`を作成し、ECRにpushしたコンテナを`ProtocolConfiguration: HTTP`で実行する。

## Project Structure

```text
.
├── agent/
│   ├── Dockerfile
│   ├── Gemfile
│   ├── config.ru
│   └── ruby_llm_agent/
│       ├── app.rb
│       └── bedrock_config.rb
├── infra/
│   └── ruby_llm_agentcore_stack.py
├── tests/
│   └── test_stack.py
├── app.py
├── cdk.json
└── requirements.txt
```

`agent/`はAgentCore Runtimeで動くRubyコンテナ本体。`infra/`はRuntime、ECR、IAM Roleを作るCDKコード。

## Runtime Contract

AgentCore RuntimeのHTTPプロトコルでは、コンテナが以下を満たす必要がある。

- `0.0.0.0:8080`で待ち受ける
- `POST /invocations`でJSONを受け取り、JSONまたはSSEを返す
- `GET /ping`でヘルスチェックを返す
- ARM64コンテナとしてビルドする

このプロジェクトでは通常のJSONレスポンスのみ実装している。SSE/WebSocket streamingは未実装。

## Local Run

ローカルのmacOS Rubyが古い場合があるため、実際の実行確認はDockerを推奨する。

### Docker

```bash
docker build -t ruby-llm-agentcore-demo:local agent
docker run --rm -p 18080:8080 ruby-llm-agentcore-demo:local
```

別ターミナル:

```bash
curl -s http://localhost:18080/ping
curl -s http://localhost:18080/invocations \
  -H 'content-type: application/json' \
  -d '{"prompt":"RubyLLMを一文で説明して"}'
```

ローカルで`/invocations`まで成功させるには、Bedrockを呼べるAWS認証情報が必要。

```bash
export AWS_REGION=ap-northeast-1
export BEDROCK_MODEL_ID=jp.anthropic.claude-sonnet-4-6
```

RubyLLMには、`Aws::CredentialProviderChain`で解決した一時認証情報を`bedrock_api_key`、`bedrock_secret_key`、`bedrock_session_token`として渡す。AgentCore Runtime上では実行ロール由来の認証情報が解決される想定。

### Rack直接起動

Ruby 3.2以上がある場合は、Dockerなしでも起動できる。

```bash
cd agent
bundle install
bundle exec rackup --host 0.0.0.0 --port 8080 config.ru
```

## Deploy

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt

cdk bootstrap
cdk deploy
```

このスタックは以下を作成する。

- ECR repository: `ruby-llm-agentcore-demo`
- Docker image asset
- AgentCore Runtime: `RubyLLMAgentCoreDemoRuntime`
- Runtime実行用IAM Role
- CloudWatch Logs向け権限
- Bedrock model invoke権限

モデルを変える場合:

```bash
cdk deploy -c modelId=jp.anthropic.claude-sonnet-4-6
```

ap-northeast-1では、既存のStrands Agentsデモと同じく`jp.anthropic.claude-sonnet-4-6`をデフォルトにしている。

## Invoke

デプロイ後、CloudFormation Outputの`AgentRuntimeArn`を使って呼び出す。

```bash
aws bedrock-agentcore invoke-agent-runtime \
  --agent-runtime-arn "$AGENT_RUNTIME_ARN" \
  --runtime-session-id "$(uuidgen | tr '[:upper:]' '[:lower:]')" \
  --payload '{"prompt":"Hello from RubyLLM"}' \
  /tmp/agentcore-response.json
```

レスポンス本文:

```bash
cat /tmp/agentcore-response.json
```

`runtimeSessionId`は33文字以上が必要。UUIDを使うのが無難。

## Troubleshooting

### Received error (500) from runtime

AgentCoreの画面やCLIでは、Runtime内の例外が以下のように丸められることがある。

```text
Received error (500) from runtime. Please check your CloudWatch logs for more information.
```

まず対象Runtimeのロググループを探す。

```bash
aws logs describe-log-groups \
  --region ap-northeast-1 \
  --log-group-name-prefix /aws/bedrock-agentcore

aws logs describe-log-groups \
  --region ap-northeast-1 \
  --log-group-name-prefix /aws/vendedlogs/bedrock-agentcore
```

今回の検証で踏んだ主な原因:

- RubyGems版`ruby_llm 1.16.0`には`bedrock_credential_provider`がなかった
- `us.anthropic...`系のinference profileをap-northeast-1で使うと不整合になりやすい
- RubyLLMのモデルレジストリにないBedrock inference profileを使うため、`assume_model_exists: true`が必要
- AgentCoreのアプリケーショントレースだけではRuby例外の詳細が見えない場合がある

### デバッグ用レスポンス

一時的にRuntime環境変数へ以下を入れると、例外時にHTTP 200でエラーJSONを返す。

```text
DEBUG_RESPONSE_ERRORS=1
```

これは原因切り分け用。例外クラスやmessageがクライアントへ返るため、通常運用では無効にする。

### ローカルで MissingCredentialsError が出る

ローカルDockerではAgentCore Runtimeの実行ロールが存在しないため、AWS認証情報がないとBedrock呼び出しに失敗する。

```text
Aws::Errors::MissingCredentialsError
```

`aws sts get-caller-identity`が成功する状態にしてから確認する。

## Notes

- RuntimeのHTTPプロトコルはポート`8080`、`/invocations`を使う。
- AgentCore Runtimeのセッションは最大8時間、アイドル15分で終了する。長期記憶はAgentCore Memoryなど外部の永続層に寄せる。
- この初期版は通常のJSONレスポンスだけを返す。RubyLLMのstreamingをSSE/WebSocketに載せる実装は別途追加する。
- RubyGems版`ruby_llm 1.16.0`には`bedrock_credential_provider`がないため、AWS SDKで解決した一時認証情報を静的キー設定へ渡している。
- Bedrock inference profile形式のモデルIDを使うため、RubyLLM呼び出しでは`assume_model_exists: true`を指定する。
- ap-northeast-1では既存Strandsデモと同じく`jp.anthropic.claude-sonnet-4-6`をデフォルトにしている。

## Verification

ローカルで確認したコマンド:

```bash
ruby -c agent/ruby_llm_agent/app.rb
ruby -c agent/ruby_llm_agent/bedrock_config.rb
env JSII_RUNTIME_PACKAGE_CACHE_ROOT=/tmp/jsii-package-cache \
  JSII_SILENCE_WARNING_UNTESTED_NODE_VERSION=1 \
  .venv/bin/pytest -q
docker build -t ruby-llm-agentcore-demo:local agent
```

## References

- [Amazon Bedrock AgentCore overview](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/what-is-bedrock-agentcore.html)
- [AgentCore Runtime](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/agents-tools-runtime.html)
- [AgentCore Runtime service contract](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/runtime-service-contract.html)
- [Invoke an AgentCore Runtime agent](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/runtime-invoke-agent.html)
- [RubyLLM provider configuration](https://rubyllm.com/configuration/)
