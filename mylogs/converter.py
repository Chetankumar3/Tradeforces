import json

# ===== File Locations =====
SOURCE_FILE = r"messages.json"
TARGET_FILE = r"extracted.json"
# ==========================

def extract_payloads(source_file, target_file):
    with open(source_file, "r", encoding="utf-8") as f:
        data = json.load(f)

    payloads = []

    for record in data:
        payload = record.get("value", {}).get("payload")
        if payload is not None:
            payloads.append(payload)

    with open(target_file, "w", encoding="utf-8") as f:
        json.dump(payloads, f, indent=4, ensure_ascii=False)

    print(f"Extracted {len(payloads)} payloads to {target_file}")

if __name__ == "__main__":
    extract_payloads(SOURCE_FILE, TARGET_FILE)