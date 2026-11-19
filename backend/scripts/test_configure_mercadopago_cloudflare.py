import json
import re
import subprocess
import unittest
from unittest.mock import patch

from scripts.configure_mercadopago_cloudflare import (
    collect_secrets,
    parse_secret_names,
    run_wrangler,
)


class ConfigureMercadoPagoCloudflareTests(unittest.TestCase):
    def test_parses_secret_names_without_values(self):
        names = parse_secret_names(
            '[{"name":"JWT_SECRET","type":"secret_text"},'
            '{"name":"MERCADOPAGO_POINT_CLIENT_SECRET","type":"secret_text"}]'
        )

        self.assertEqual(
            names,
            {"JWT_SECRET", "MERCADOPAGO_POINT_CLIENT_SECRET"},
        )

    def test_keeps_existing_encryption_key_and_separates_marketplace_and_point(self):
        values = iter(
            [
                "marketplace-client-id",
                "marketplace-client-secret",
                "marketplace-webhook-secret",
                "point-client-id",
                "point-client-secret",
                "point-webhook-secret",
            ]
        )
        prompt = lambda _label: next(values)

        payload = collect_secrets(
            {"MERCADOPAGO_ENCRYPTION_KEY"},
            prompt,
            lambda _label: self.fail("confirmation is not needed"),
        )

        self.assertEqual(payload["MERCADOPAGO_CLIENT_ID"], "marketplace-client-id")
        self.assertEqual(payload["MERCADOPAGO_POINT_CLIENT_ID"], "point-client-id")
        self.assertNotIn("MERCADOPAGO_ENCRYPTION_KEY", payload)
        self.assertEqual(
            payload["MERCADOPAGO_POINT_WEBHOOK_URL"],
            "https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago/point",
        )

    def test_generates_a_key_only_after_explicit_confirmation(self):
        values = iter(
            [
                "marketplace-client-id",
                "marketplace-client-secret",
                "marketplace-webhook-secret",
                "point-client-id",
                "point-client-secret",
                "point-webhook-secret",
                "",
            ]
        )
        payload = collect_secrets(
            set(),
            lambda _label: next(values),
            lambda _label: "GERAR",
        )

        self.assertRegex(payload["MERCADOPAGO_ENCRYPTION_KEY"], re.compile(r"^[a-f0-9]{64}$"))

    def test_bulk_values_are_sent_on_stdin_not_in_command_arguments(self):
        payload = {"MERCADOPAGO_CLIENT_SECRET": "not-in-argv"}
        completed = subprocess.CompletedProcess(args=[], returncode=0, stdout="", stderr="")

        with patch(
            "scripts.configure_mercadopago_cloudflare.subprocess.run",
            return_value=completed,
        ) as run:
            result = run_wrangler(["secret", "bulk"], json.dumps(payload))

        self.assertEqual(result.returncode, 0)
        args, kwargs = run.call_args
        self.assertNotIn("not-in-argv", args[0])
        self.assertEqual(kwargs["input"], json.dumps(payload))
        self.assertTrue(kwargs["capture_output"])


if __name__ == "__main__":
    unittest.main()
