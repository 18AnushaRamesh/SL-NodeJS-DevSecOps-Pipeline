#!/usr/bin/env bash
set -euo pipefail
mkdir -p reports
case "$1" in
  build)
    npm ci --ignore-scripts --no-audit --no-fund
    node --check app.js
    node --check weather-http.cjs
    ./node_modules/.bin/mocha test --reporter xunit > reports/tests.xml
    ;;
  snyk)
    : "${SNYK_TOKEN:?Configure SNYK_TOKEN first}"
    env -u SNYK_TOKEN npm ci --ignore-scripts --no-audit --no-fund
    tools=$(mktemp -d)
    env -u SNYK_TOKEN npm install --prefix "$tools" --no-audit --no-fund snyk
    scan() {
      local name=$1 rc=0
      shift
      "$tools/node_modules/.bin/snyk" "$@" --json > "reports/$name.json" || rc=$?
      echo "$name exit $rc" | tee -a reports/status.txt
      if ((rc > 1)); then
        node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.error(JSON.stringify(r.error || r.message || r.code || "See report").slice(0,450))' "reports/$name.json"
        return 1
      fi
      node -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))' "reports/$name.json"
    }
    failed=0
    scan sca test --file=package.json --dev || failed=1
    scan sast code test || failed=1
    exit "$failed"
    ;;
  dast)
    suffix="$$-$RANDOM"
    net="lab-$suffix"
    app="weather-$suffix"
    zap="baseline-$suffix"
    cleanup() {
      docker rm -fv "$app" "$zap" >/dev/null 2>&1 || :
      docker volume rm "$zap" >/dev/null 2>&1 || :
      docker network rm "$net" >/dev/null 2>&1 || :
    }
    docker network create --internal "$net"
    trap cleanup EXIT
    docker create --name "$app" --network "$net" --network-alias weather -w /app node:22-alpine node weather-http.cjs
    docker cp weather-http.cjs "$app":/app/
    docker cp prepared-for-the-weather.js "$app":/app/
    docker start "$app"
    for i in {1..20}; do
      if docker exec "$app" wget -qO- http://127.0.0.1:3000/ > reports/weather.json; then break; fi
      sleep 1
    done
    grep -q '"umbrella":true' reports/weather.json
    rc=0
    docker volume create "$zap"
    docker run --rm --network none -v "$zap":/work node:22-alpine chmod 777 /work
    docker create --name "$zap" --network "$net" -v "$zap":/zap/wrk ghcr.io/zaproxy/zaproxy:stable zap-baseline.py -t http://weather:3000/ -m 1 -r baseline.html -J baseline.json
    docker start -a "$zap" || rc=$?
    rc=$(docker inspect -f '{{.State.ExitCode}}' "$zap")
    echo "ZAP exit $rc" > reports/zap-status.txt
    docker cp "$zap":/zap/wrk/baseline.html reports/
    docker cp "$zap":/zap/wrk/baseline.json reports/
    test -s reports/baseline.html
    test -s reports/baseline.json
    [[ "$rc" == 0 || "$rc" == 2 ]]
    ;;
  release)
    mkdir -p release
    cp app.js fetch-weather.js prepared-for-the-weather.js weather-http.cjs package.json package-lock.json release/
    cd release
    sha256sum *.js *.cjs *.json > SHA256SUMS
    sha256sum -c SHA256SUMS
    printf 'Source package only. Revision %s. UTC %s\n' "$CODEBUILD_RESOLVED_SOURCE_VERSION" "$(date -u)" > release.txt
    ;;
  *) exit 64 ;;
esac
