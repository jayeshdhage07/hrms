#!/bin/bash
# Invoke the upstream StaticSitesClient directly from the content-addressed Linux image.
set -euo pipefail
image=mcr.microsoft.com/appsvc/staticappsclient@sha256:c54976d8ae2afd77b24cb0bef15e7a24fc01ccc0b6ee2e2cfa0691e4a24518fd
[[ "$GITHUB_REF" == refs/heads/master && $(cat web/release.txt) == "$GITHUB_SHA" ]]
docker pull --platform linux/amd64 "$image"
key=$(az staticwebapp secrets list --name "$SITE" --resource-group "$GROUP" --query properties.apiKey -o tsv)
[[ -n $key ]]
echo "::add-mask::$key"
export INPUT_AZURE_STATIC_WEB_APPS_API_TOKEN="$key"
docker run --rm --pull never --platform linux/amd64 \
    --mount "type=bind,source=$PWD/web,target=/github/workspace/web" \
    --mount "type=bind,source=$GITHUB_EVENT_PATH,target=/github/workflow/event.json,readonly" \
    --env GITHUB_WORKSPACE=/github/workspace --env GITHUB_EVENT_PATH=/github/workflow/event.json \
    --env GITHUB_ACTIONS=true --env GITHUB_SERVER_URL --env GITHUB_REPOSITORY --env GITHUB_EVENT_NAME \
    --env GITHUB_REF --env GITHUB_SHA --env GITHUB_ACTOR --env GITHUB_RUN_ID --env GITHUB_WORKFLOW \
    --env INPUT_AZURE_STATIC_WEB_APPS_API_TOKEN --env INPUT_ACTION=upload \
    --env INPUT_APP_LOCATION=web --env INPUT_OUTPUT_LOCATION= --env INPUT_PRODUCTION_BRANCH=master \
    --env INPUT_SKIP_APP_BUILD=true --env INPUT_SKIP_API_BUILD=true \
    --workdir /bin/staticsites --entrypoint /bin/staticsites/StaticSitesClient "$image" upload
