#!/usr/bin/env python3
"""AWS cost and orphan resource auditor for CI/Ops pipelines."""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass, field
from typing import Any

import boto3
from botocore.exceptions import BotoCoreError, ClientError, NoCredentialsError, TokenRetrievalError

EC2_ACTIVE_STATES = ("running", "pending", "stopping", "stopped")
NAT_ACTIVE_STATES = ("available", "pending")


@dataclass
class AuditFindings:
    region: str
    ec2_instances: list[str] = field(default_factory=list)
    nat_gateways: list[str] = field(default_factory=list)
    load_balancers: list[str] = field(default_factory=list)
    unassociated_eips: list[str] = field(default_factory=list)
    orphan_volumes: list[str] = field(default_factory=list)

    def to_dict(self) -> dict[str, Any]:
        categories = {
            "ec2_instances": self.ec2_instances,
            "nat_gateways": self.nat_gateways,
            "load_balancers": self.load_balancers,
            "unassociated_eips": self.unassociated_eips,
            "orphan_volumes": self.orphan_volumes,
        }
        return {
            "region": self.region,
            "total_findings": self.total_count(),
            "counts": {k: len(v) for k, v in categories.items()},
            "resources": categories,
        }

    def total_count(self) -> int:
        return (
            len(self.ec2_instances)
            + len(self.nat_gateways)
            + len(self.load_balancers)
            + len(self.unassociated_eips)
            + len(self.orphan_volumes)
        )


class AuditAuthError(Exception):
    """Raised when AWS credentials, SSO tokens, or IAM permissions fail."""


def build_session(profile: str | None, region: str | None) -> tuple[boto3.Session, str]:
    session = boto3.Session(profile_name=profile, region_name=region)
    resolved_region = session.region_name
    if not resolved_region:
        raise AuditAuthError("AWS region is not configured. Pass --region or set AWS_REGION.")
    return session, resolved_region


def _paginate_ids(
    client: Any,
    operation: str,
    result_key: str,
    extractor: Any,
    **kwargs: Any,
) -> list[str]:
    paginator = client.get_paginator(operation)
    ids: list[str] = []
    for page in paginator.paginate(**kwargs):
        for item in page.get(result_key, []):
            value = extractor(item)
            if value:
                ids.append(value)
    return ids


def collect_findings(session: boto3.Session, region: str) -> AuditFindings:
    ec2 = session.client("ec2", region_name=region)
    elbv2 = session.client("elbv2", region_name=region)

    findings = AuditFindings(region=region)

    try:
        # Active/stopped EC2 instances still incur compute or storage overhead.
        ec2_paginator = ec2.get_paginator("describe_instances")
        for page in ec2_paginator.paginate(
            Filters=[{"Name": "instance-state-name", "Values": list(EC2_ACTIVE_STATES)}]
        ):
            for reservation in page.get("Reservations", []):
                for inst in reservation.get("Instances", []):
                    findings.ec2_instances.append(inst["InstanceId"])

        # NAT gateways bill hourly plus data processing while provisioned.
        findings.nat_gateways = _paginate_ids(
            ec2,
            "describe_nat_gateways",
            "NatGateways",
            lambda nat: nat["NatGatewayId"],
            Filter=[{"Name": "state", "Values": list(NAT_ACTIVE_STATES)}],
        )

        # ALB/NLB resources carry baseline hourly charges regardless of traffic.
        findings.load_balancers = _paginate_ids(
            elbv2,
            "describe_load_balancers",
            "LoadBalancers",
            lambda lb: lb["LoadBalancerArn"],
        )

        # Unassociated EIPs incur hourly charges (~$0.005/hr).
        eip_resp = ec2.describe_addresses()
        for addr in eip_resp.get("Addresses", []):
            if not addr.get("AssociationId"):
                eip_id = addr.get("AllocationId") or addr.get("PublicIp", "unknown-eip")
                findings.unassociated_eips.append(eip_id)

        # Available EBS volumes are unattached but still billed by capacity.
        findings.orphan_volumes = _paginate_ids(
            ec2,
            "describe_volumes",
            "Volumes",
            lambda vol: vol["VolumeId"],
            Filters=[{"Name": "status", "Values": ["available"]}],
        )
    except (NoCredentialsError, TokenRetrievalError) as exc:
        raise AuditAuthError(f"Authentication failed (run 'aws sso login' or refresh credentials): {exc}") from exc
    except ClientError as exc:
        code = exc.response.get("Error", {}).get("Code", "Unknown")
        message = exc.response.get("Error", {}).get("Message", str(exc))
        if code in {"AuthFailure", "UnauthorizedOperation", "AccessDenied", "ExpiredToken", "RequestExpired"}:
            raise AuditAuthError(f"AWS authorization/token error [{code}]: {message}") from exc
        raise AuditAuthError(f"AWS API error [{code}]: {message}") from exc
    except BotoCoreError as exc:
        raise AuditAuthError(f"Boto3 client error: {exc}") from exc

    return findings


def render_text_report(findings: AuditFindings) -> str:
    sections = [
        ("EC2 Instances", findings.ec2_instances),
        ("NAT Gateways", findings.nat_gateways),
        ("Load Balancers", findings.load_balancers),
        ("Unassociated EIPs", findings.unassociated_eips),
        ("Orphan EBS Volumes", findings.orphan_volumes),
    ]
    lines = [f"AWS Resource Audit ({findings.region})", "-" * 44]
    for label, ids in sections:
        preview = ", ".join(ids) if ids else "-"
        lines.append(f"{label:<22}: {len(ids):>3} | {preview}")
    lines.append("-" * 44)
    lines.append(f"Total findings: {findings.total_count()}")
    return "\n".join(lines)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Audit AWS account for active and orphaned billable resources.")
    parser.add_argument("--region", help="AWS region override (defaults to profile/env region).")
    parser.add_argument("--profile", help="AWS CLI profile name.")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit machine-readable JSON output.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        session, region = build_session(profile=args.profile, region=args.region)
        findings = collect_findings(session, region)
    except AuditAuthError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    if args.as_json:
        print(json.dumps(findings.to_dict(), indent=2))
    else:
        print(render_text_report(findings))

    return 1 if findings.total_count() > 0 else 0


if __name__ == "__main__":
    sys.exit(main())