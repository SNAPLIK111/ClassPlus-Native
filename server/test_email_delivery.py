"""Offline provider tests: no real email, external HTTP or credentials."""
import os,json,unittest
from unittest.mock import patch
import email_auth

class EmailDeliveryTests(unittest.TestCase):
    def test_google_relay_and_failure(self):
        env={"MAIL_PROVIDER":"google_script","GOOGLE_MAIL_URL":"https://script.google.com/macros/s/test/exec",
             "GOOGLE_MAIL_TOKEN":"t"*48,"EMAIL_CODE_SECRET":"s"*48}
        with patch.dict(os.environ,env,clear=True),patch("urllib.request.urlopen") as send:
            self.assertTrue(email_auth.configured())
            send.return_value.__enter__.return_value.read.return_value=b'{"ok":true}'
            email_auth.deliver("test@example.com","123456")
            request=send.call_args.args[0]
            self.assertEqual(json.loads(request.data),{"token":"t"*48,"email":"test@example.com","code":"123456"})
            send.return_value.__enter__.return_value.read.return_value=b'{"ok":false}'
            with self.assertRaises(RuntimeError):email_auth.deliver("test@example.com","123456")
            os.environ["GOOGLE_MAIL_URL"]="https://example.com/exec"
            self.assertFalse(email_auth.configured())

    def test_smtp_uses_tls(self):
        env={"MAIL_PROVIDER":"smtp","SMTP_HOST":"smtp.gmail.com","SMTP_USER":"test@gmail.com",
             "SMTP_PASSWORD":"fake-test","SMTP_PORT":"587","EMAIL_CODE_SECRET":"s"*48}
        with patch.dict(os.environ,env,clear=True),patch("smtplib.SMTP") as connection:
            self.assertTrue(email_auth.configured())
            email_auth.deliver("test@example.com","123456")
            smtp=connection.return_value.__enter__.return_value
            smtp.starttls.assert_called_once()
            smtp.login.assert_called_once_with("test@gmail.com","fake-test")
            msg=smtp.send_message.call_args.args[0]
            self.assertEqual(msg["To"],"test@example.com")
            self.assertIn("123456",msg.get_content())
            self.assertLess([x[0] for x in smtp.method_calls].index("starttls"),[x[0] for x in smtp.method_calls].index("login"))

    def test_resend_compatibility_and_secret(self):
        env={"RESEND_API_KEY":"fake","MAIL_FROM":"test@example.com","EMAIL_CODE_SECRET":"s"*48}
        with patch.dict(os.environ,env,clear=True),patch("urllib.request.urlopen") as send:
            self.assertTrue(email_auth.configured())
            email_auth.deliver("test@example.com","123456")
            self.assertEqual(send.call_args.args[0].full_url,"https://api.resend.com/emails")
            del os.environ["EMAIL_CODE_SECRET"]
            self.assertFalse(email_auth.configured())

if __name__=="__main__":unittest.main()
