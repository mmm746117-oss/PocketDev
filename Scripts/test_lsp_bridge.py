import json
import os
from pathlib import Path
import shutil
import ssl
import subprocess
import sys
import tempfile
import unittest
import urllib.request
import urllib.error
import time
import socket
from lsp_bridge import validated, query

class BridgeTests(unittest.TestCase):
    def fixture(self):
        return {"path":"sample.py","language":"python","text":"name = 'abc'\nname.up","method":"textDocument/completion","position":{"line":1,"character":7}}

    def test_path_and_position(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            for path in ("../secret.py","/etc/passwd",".git/config","C:\\secret"):
                with self.assertRaises(ValueError):
                    validated(root,{**self.fixture(),"path":path})
            with self.assertRaises(ValueError):
                validated(root,{**self.fixture(),"position":{"line":90,"character":0}})
            (root/"alias.py").symlink_to(root.parent/"outside.py")
            with self.assertRaises(ValueError):
                validated(root,{**self.fixture(),"path":"alias.py"})
            self.assertTrue(validated(root,self.fixture())[0].endswith("sample.py"))

    def test_real_server_over_https(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            workspace = root/"workspace"
            workspace.mkdir()
            cert,key = root/"cert.pem",root/"key.pem"
            subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","1","-subj","/CN=localhost",
                "-addext","subjectAltName=DNS:localhost,IP:127.0.0.1","-keyout",str(key),"-out",str(cert)],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            with socket.socket() as s:
                s.bind(("127.0.0.1",0))
                port = s.getsockname()[1]
            token = "fixture-only-token-0123456789-abcdef"
            command = [sys.executable,str(Path(__file__).with_name("lsp_bridge.py")),"--root",str(workspace),"--cert",str(cert),"--key",str(key),"--port",str(port),"--",sys.executable,"-m","pylsp"]
            process = subprocess.Popen(command,env={**os.environ,"POCKETDEV_LSP_TOKEN":token},stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
            try:
                # The bridge emits one ready line, bounded by the CI job deadline.
                self.assertIn(b"listening",process.stdout.readline())
                context = ssl.create_default_context(cafile=str(cert))
                endpoint = f"https://127.0.0.1:{port}/lsp"
                def call(payload, credential=token):
                    req = urllib.request.Request(endpoint,data=json.dumps(payload).encode(),headers={"Authorization":"Bearer "+credential,"Content-Type":"application/json"})
                    with urllib.request.urlopen(req,context=context,timeout=20) as response:
                        return json.load(response)["result"]
                with self.assertRaises(urllib.error.HTTPError) as e:
                    call(self.fixture(),"wrong")
                self.assertEqual(e.exception.code,403)
                result = call(self.fixture())
                items = result.get("items",[]) if isinstance(result,dict) else result
                self.assertTrue(any(item.get("label","").startswith("upper") for item in items), "real Jedi completion missing")
                text = "def greet():\n    return 1\n\ngreet()"
                definition = call({**self.fixture(),"text":text,"method":"textDocument/definition","position":{"line":3,"character":2}})
                self.assertTrue(definition)
                self.assertEqual(definition[0]["range"]["start"]["line"],0)
                self.assertFalse((workspace/"sample.py").exists(), "snapshot was written to host disk")
            finally:
                process.terminate()
                process.wait(timeout=5)
                process.stdout.close()

if __name__ == "__main__":
    unittest.main()
