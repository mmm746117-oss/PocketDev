import json
import pathlib
import shutil
import ssl
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.request
import urllib.error
import gateway

class RemoteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp=tempfile.TemporaryDirectory()
        cls.root=pathlib.Path(cls.tmp.name)
        cls.worker=cls.root/"worker"
        subprocess.run(["rustc","--edition=2021","-O",str(pathlib.Path(__file__).with_name("main.rs")),"-o",str(cls.worker)],check=True)
        cls.tools={"c":shutil.which("cc"),"cpp":shutil.which("c++"),"python":sys.executable,
                   "rust":subprocess.check_output(["rustup","which","rustc"],text=True).strip(),"javascript":shutil.which("node")}
        cert=cls.root/"cert.pem";key=cls.root/"key.pem"
        subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-keyout",str(key),"-out",str(cert),
                        "-days","1","-subj","/CN=localhost","-addext","subjectAltName=DNS:localhost"],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        cls.token="fixture-token-"+"a"*32
        cls.server=gateway.make_server("127.0.0.1",0,cls.worker,cls.token,cert,key,cls.tools)
        cls.context=ssl.create_default_context(cafile=str(cert))
        cls.thread=threading.Thread(target=cls.server.serve_forever,daemon=True)
        cls.thread.start()
    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown();cls.server.server_close();cls.thread.join();cls.tmp.cleanup()
    def request(self,lang,source,operation="run",token=None):
        obj={"version":1,"language":lang,"operation":operation,"source":source}
        return self.send(obj,token)
    def send(self,obj,token=None):
        req=urllib.request.Request("https://localhost:%d/run"%self.server.server_port,
             data=json.dumps(obj).encode(),headers={"Content-Type":"application/json","Authorization":"Bearer "+(token or self.token)})
        with urllib.request.urlopen(req,context=self.context,timeout=30) as response:
            return json.load(response)
    def test_real_c_cpp_rust(self):
        for lang,source in [("c",'#include <stdio.h>\nint main(){printf("42");}'),
                            ("cpp",'#include <iostream>\nint main(){std::cout<<42;}'),
                            ("rust",'fn main(){println!("{}", 42);}')]:
            result=self.request(lang,source)
            self.assertEqual(result["status"],"ok",result)
            self.assertIn("42",result["output"])
        self.assertEqual(self.request("c","bad C","compile")["status"],"failed")
    def test_auth_and_schema(self):
        with self.assertRaises(urllib.error.HTTPError) as err:
            self.request("python","print(42)",token="wrong")
        self.assertEqual(err.exception.code,403)
        with self.assertRaises(urllib.error.HTTPError) as err:
            self.request("shell","echo bad")
        self.assertEqual(err.exception.code,400)
        self.assertEqual(self.request("python","print(42)")["output"].strip(),"42")
        self.assertEqual(self.request("python","import os; print(os.getenv('POCKETDEV_REMOTE_TOKEN'))")["output"].strip(),"None")
    def test_real_bundles(self):
        fixtures = [
            ("c","src/main.c",{"src/main.c":'#include "helper.h"\n#include <stdio.h>\nint main(){printf("%d",answer());}',"src/helper.h":"int answer(void);","src/helper.c":"int answer(void){return 42;}"}),
            ("cpp","main.cpp",{"main.cpp":'#include <iostream>\nint answer(); int main(){std::cout<<answer();}',"helper.cpp":"int answer(){return 42;}"}),
            ("rust","src/main.rs",{"src/main.rs":'mod helper; fn main(){println!("{}", helper::answer());}',"src/helper.rs":"pub fn answer()->i32{42}"}),
            ("python","src/main.py",{"src/main.py":"from helper import answer\nprint(answer())","src/helper.py":"def answer(): return 42"}),
            ("javascript","src/main.cjs",{"src/main.cjs":"console.log(require('./helper.cjs').answer())","src/helper.cjs":"exports.answer=()=>42;"})
        ]
        for lang,entry,files in fixtures:
            result=self.send({"version":2,"language":lang,"operation":"run","entry":entry,"files":[{"path":p,"text":s} for p,s in files.items()]})
            self.assertEqual(result["status"],"ok",(lang,result))
            self.assertIn("42",result["output"])
    def test_bundle_rejection(self):
        req={"version":2,"language":"c","operation":"run","entry":"main.c","files":[{"path":"main.c","text":"int main(){}"}]}
        for invalid in ["../x.c","/x.c","-flag.c","src/.hidden.c","token.c","main.C","main.c/x.c"]:
            with self.assertRaises(ValueError):
                gateway.validate(dict(req,files=req["files"]+[{"path":invalid,"text":""}]))
        with self.assertRaises(ValueError):
            gateway.validate(dict(req,entry="missing.c"))
    def test_limits(self):
        req={"version":1,"language":"python","operation":"run","source":"while True: pass"}
        self.assertEqual(gateway.execute(self.worker,self.tools,req,timeout=0.25)["status"],"timeout")
        self.assertEqual(self.request("python","print('a'*100000)")["status"],"output_limit")
        with self.assertRaises(ValueError):
            gateway.validate(dict(req,source="a"*(gateway.MAX_SOURCE+1)))
if __name__=="__main__":
    unittest.main()
