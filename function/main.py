import os
import time
import urllib.request
import functions_framework
from flask import jsonify
from google.cloud import compute_v1


def update_dns(ip: str) -> dict:
    """Update DNS with the new IP address."""
    dns_domain = os.environ.get("DNS_DOMAIN", "")
    dns_token = os.environ.get("DNS_TOKEN", "")

    if not dns_domain or not dns_token:
        return {"dns_updated": False, "reason": "DNS not configured"}

    url = f"https://www.duckdns.org/update?domains={dns_domain}&token={dns_token}&ip={ip}"

    try:
        with urllib.request.urlopen(url, timeout=10) as response:
            result = response.read().decode("utf-8").strip()
            if result == "OK":
                return {"dns_updated": True, "domain": f"{dns_domain}.duckdns.org"}
            else:
                return {"dns_updated": False, "reason": f"DuckDNS returned: {result}"}
    except Exception as e:
        return {"dns_updated": False, "reason": str(e)}


def get_instance_ip(client: compute_v1.InstancesClient, project: str, zone: str, instance: str) -> str:
    """Get the external IP of an instance."""
    info = client.get(project=project, zone=zone, instance=instance)
    for iface in info.network_interfaces:
        for ac in iface.access_configs:
            if ac.nat_i_p:
                return ac.nat_i_p
    return None


def wait_for_ip(client: compute_v1.InstancesClient, project: str, zone: str, instance: str, max_wait: int = 30) -> str:
    """Wait for instance to get an external IP after starting."""
    for _ in range(max_wait):
        ip = get_instance_ip(client, project, zone, instance)
        if ip:
            return ip
        time.sleep(1)
    return None


@functions_framework.http
def start_server(request):
    headers = {"Access-Control-Allow-Origin": "*", "Content-Type": "application/json"}

    if request.method == "OPTIONS":
        return ("", 204, {**headers, "Access-Control-Allow-Methods": "GET"})

    project = os.environ.get("PROJECT_ID")
    zone = os.environ.get("ZONE")
    instance = os.environ.get("INSTANCE_NAME")
    secret = os.environ.get("SECRET_TOKEN")
    port = os.environ.get("GAME_PORT", "25565")

    if request.args.get("secret") != secret:
        return jsonify({"error": "Invalid or missing secret"}), 403, headers

    try:
        client = compute_v1.InstancesClient()
        info = client.get(project=project, zone=zone, instance=instance)
        status = info.status

        if status == "RUNNING":
            ip = get_instance_ip(client, project, zone, instance)
            dns_result = update_dns(ip) if ip else {"dns_updated": False}
            return jsonify({
                "status": "already_running",
                "ip": ip,
                "port": port,
                "connection": f"{ip}:{port}" if ip else None,
                **dns_result
            }), 200, headers

        if status in ["STAGING", "PROVISIONING"]:
            return jsonify({"status": "starting", "port": port}), 200, headers

        if status in ["STOPPING", "SUSPENDING"]:
            return jsonify({"status": status.lower(), "message": "Please wait and try again"}), 409, headers

        if status in ["TERMINATED", "SUSPENDED"]:
            client.start(project=project, zone=zone, instance=instance)
            ip = wait_for_ip(client, project, zone, instance, max_wait=30)
            dns_result = update_dns(ip) if ip else {"dns_updated": False, "reason": "No IP assigned yet"}

            return jsonify({
                "status": "starting",
                "message": "Server starting, ready in 1-2 minutes",
                "ip": ip,
                "port": port,
                "connection": f"{ip}:{port}" if ip else None,
                **dns_result
            }), 200, headers

        return jsonify({"error": f"Unknown status: {status}"}), 500, headers

    except Exception as e:
        return jsonify({"error": str(e)}), 500, headers
