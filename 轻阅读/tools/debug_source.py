#!/usr/bin/env python3
"""
AI / CLI 书源实时调试与热更新脚本
对接重构后的 NAS 后端 `/api/5/debugSource`、`/api/5/getbookSources`、`/api/5/editbookSources`。

用法示例：
  # 1. 调试 NAS 上已保存的书源
  python debug_source.py --base http://192.168.1.10:8081 --token <TOKEN> --url https://example.com --key 我的

  # 2. 用本地修改好的书源 JSON 文件直接试跑（不覆盖 NAS）
  python debug_source.py --base http://192.168.1.10:8081 --token <TOKEN> --json-file source.json --key 我的

  # 3. 试跑成功后直接保存覆盖到 NAS
  python debug_source.py --base http://192.168.1.10:8081 --token <TOKEN> --json-file source.json --url https://example.com --save --key 我的
"""
import argparse
import json
import sys
import urllib.parse
import urllib.request


def post_json(url: str, payload: dict, timeout: int = 90) -> dict:
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=data,
        headers={"Content-Type": "application/json; charset=utf-8"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def get_json(url: str, timeout: int = 30) -> dict:
    with urllib.request.urlopen(url, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main():
    parser = argparse.ArgumentParser(description="轻阅读 NAS 书源实时调试工具")
    parser.add_argument("--base", required=True, help="NAS 后端地址，如 http://192.168.1.10:8081")
    parser.add_argument("--token", required=True, help="登录后的 accessToken")
    parser.add_argument("--url", default="", help="已保存书源的 bookSourceUrl")
    parser.add_argument("--json-file", default="", help="本地书源 JSON 文件路径")
    parser.add_argument("--key", default="我的", help="搜索关键词或书籍详情 URL")
    parser.add_argument("--dump", action="store_true", help="从 NAS 导出指定 --url 的书源 JSON")
    parser.add_argument("--save", action="store_true", help="将 --json-file 保存到 NAS 后再调试")
    args = parser.parse_args()

    base = args.base.rstrip("/")
    tok = urllib.parse.quote(args.token)

    if args.dump:
        if not args.url:
            print("错误: --dump 需要提供 --url", file=sys.stderr)
            sys.exit(1)
        q = urllib.parse.urlencode({"accessToken": args.token, "id": args.url})
        res = get_json(f"{base}/api/5/getbookSources?{q}")
        if not res.get("isSuccess"):
            print(f"导出失败: {res.get('errorMsg')}", file=sys.stderr)
            sys.exit(1)
        raw = res["data"]["json"]
        try:
            print(json.dumps(json.loads(raw), ensure_ascii=False, indent=2))
        except Exception:
            print(raw)
        return

    raw_source_json = ""
    if args.json_file:
        with open(args.json_file, "r", encoding="utf-8") as f:
            raw_source_json = f.read().strip()

    if args.save:
        if not raw_source_json:
            print("错误: --save 需要提供 --json-file", file=sys.stderr)
            sys.exit(1)
        res = post_json(
            f"{base}/api/5/editbookSources?accessToken={tok}",
            {"id": args.url, "json": raw_source_json},
        )
        if not res.get("isSuccess"):
            print(f"保存书源失败: {res.get('errorMsg')}", file=sys.stderr)
            sys.exit(1)
        print("✓ 书源已保存到 NAS")

    payload = {"key": args.key}
    if raw_source_json and not args.save:
        payload["sourceJson"] = raw_source_json
    elif args.url:
        payload["url"] = args.url
    elif raw_source_json:
        obj = json.loads(raw_source_json)
        payload["url"] = obj.get("bookSourceUrl", "")

    res = post_json(f"{base}/api/5/debugSource?accessToken={tok}", payload)
    if not res.get("isSuccess"):
        print(f"× 调试请求失败: {res.get('errorMsg')}", file=sys.stderr)
        sys.exit(1)

    data = res.get("data", {})
    print(f"CDP WebView: {'可用' if data.get('cdpAvailable') else '未启用'} | 耗时: {data.get('elapsedMs', 0)}ms")
    print("=" * 60)
    for line in data.get("logs", []):
        print(line)
    print("=" * 60)
    if not data.get("success", True):
        print(f"× 错误: {data.get('errorMsg')}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
