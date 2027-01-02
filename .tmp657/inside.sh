# As root in the fresh Ubuntu: tmux, node, both agents, ada's settings.
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update >/dev/null; apt-get -qq install -y tmux xz-utils >/dev/null 2>&1
curl -fsSL https://nodejs.org/dist/v22.21.1/node-v22.21.1-linux-x64.tar.xz | tar -xJ -C /usr/local --strip-components=1
npm i -g @anthropic-ai/claude-code @openai/codex 2>&1 | tail -1
mkdir -p /home/ada/rig /home/ada/.claude /home/ada/.codex /home/ada/shop /home/ada/api /home/ada/web /home/ada/docs /mnt/c/code/app
for d in shop api web docs; do echo '{"name":"shop","scripts":{"test":"echo 12 passed"}}' > /home/ada/$d/package.json; done
cp /home/ada/shop/package.json /mnt/c/code/app/
printf '{\n  "theme": "dark",\n  "permissions": {"allow": ["Read"], "defaultMode": "default", "disableAutoMode": "disable"}\n}\n' > /home/ada/.claude/settings.json
python3 - <<'P'
import json
t={"hasTrustDialogAccepted":True,"hasCompletedProjectOnboarding":True}
k="sk-ant-openbar-mock"
json.dump({"hasCompletedOnboarding":True,"lastOnboardingVersion":"9.9.9","customApiKeyResponses":{"approved":[k[-20:]],"rejected":[]},"projects":{d:t for d in ("/home/ada/shop","/home/ada/api","/home/ada/web","/home/ada/docs","/mnt/c/code/app")}},open("/home/ada/.claude.json","w"))
open("/home/ada/.codex/config.toml","w").write('model = "mock-model"\nmodel_provider = "m"\napproval_policy = "on-request"\nsandbox_mode = "read-only"\n[model_providers.m]\nname = "m"\nbase_url = "http://127.0.0.1:18710/v1"\nwire_api = "responses"\n[projects."/home/ada/web"]\ntrust_level = "trusted"\n')
open("/home/ada/.profile","a").write('''
export ANTHROPIC_BASE_URL=http://127.0.0.1:18710 ANTHROPIC_API_KEY=sk-ant-openbar-mock CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 ENABLE_TOOL_SEARCH=false LANG=C.UTF-8
(echo > /dev/tcp/127.0.0.1/18710) 2>/dev/null || { setsid nohup python3 /home/ada/rig/model.py >> /home/ada/rig/model.err 2>&1 < /dev/null & sleep 2; }
''')
P
echo "tmux new -s api \"claude 'Run the checkout tests'\"" > /home/ada/rig/tmux.sh; cat /home/ada/rig/tmux.sh
chown -R ada: /home/ada
