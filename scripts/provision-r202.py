#!/usr/bin/env python3
"""Provision one R202 test device using a local, Git-ignored configuration."""
import argparse
import base64
import binascii
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

DEMO_ROOT = Path(__file__).resolve().parents[1]
LOCAL_CONFIG = DEMO_ROOT / 'local-credentials.json'
BUNDLE = 'cn.wavenote.harmony.demo'
SANDBOX_FILES = './data/storage/el2/base/haps/entry/files/'
MATERIAL_FILENAME = 'r202-local.json'
SERIAL_PATTERN = re.compile(r'R202\d{8}[0-9a-f]{6}', re.ASCII)


def load_material(expected_serial):
    values = json.loads(LOCAL_CONFIG.read_text(encoding='utf-8'))
    if not isinstance(values, dict) or values.get('userIdentifier') != 'demo-user':
        raise ValueError('unexpected Harmony Demo user')
    serial = values.get('serialNumber')
    if not isinstance(serial, str) or not SERIAL_PATTERN.fullmatch(serial) or (expected_serial and expected_serial != serial):
        raise ValueError('unexpected R202 serial')
    signature = base64.b64decode(values['serialSignatureBase64'], validate=True)
    user_public = base64.b64decode(values['userPublicKeySpkiBase64'], validate=True)
    user_private = base64.b64decode(values['userPrivateKeyPkcs8Base64'], validate=True)
    if len(signature) != 256:
        raise ValueError('invalid R202 signature length')
    derived_public = subprocess.run(['openssl', 'pkey', '-inform', 'DER', '-pubout', '-outform', 'DER'],
                                    input=user_private, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                    check=True, timeout=10).stdout
    if len(user_public) != 294 or derived_public != user_public:
        raise ValueError('user key pair mismatch')
    return {
        'serialNumber': serial,
        'userIdentifier': 'demo-user',
        'serialSignatureBase64': base64.b64encode(signature).decode('ascii'),
        'userPublicKeySpkiBase64': base64.b64encode(user_public).decode('ascii'),
        'userPrivateKeyPkcs8Base64': base64.b64encode(user_private).decode('ascii'),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', help='Expected full R202 serial number in local-credentials.json')
    parser.add_argument('--hdc', default='hdc', help='DevEco hdc executable')
    parser.add_argument('--target', help='HDC ID of the intended USB-connected test phone')
    parser.add_argument('--check', action='store_true', help='Validate local material without contacting a phone')
    args = parser.parse_args()
    if args.serial is not None and not SERIAL_PATTERN.fullmatch(args.serial):
        parser.error('expected a complete R202 serial number with a lowercase hexadecimal suffix')
    if not args.check and not args.target:
        parser.error('--target is required when provisioning a phone')

    try:
        payload = load_material(args.serial)
        if args.check:
            print('Harmony R202 configuration and user key pair passed local validation.')
            return
        with tempfile.TemporaryDirectory(prefix='wavenote-r202-') as directory:
            material = Path(directory) / MATERIAL_FILENAME
            fd = os.open(material, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, 'w', encoding='utf-8') as destination:
                json.dump(payload, destination)
            command = [args.hdc, '-t', args.target, 'file', 'send', '-b', BUNDLE, str(material), SANDBOX_FILES]
            result = subprocess.run(command, capture_output=True, check=False, timeout=30)
            if result.returncode or b'[Fail]' in result.stdout or b'[Fail]' in result.stderr:
                parser.exit(1, 'HDC could not write to the test app sandbox. Start the signed Debug Demo and check the target.\n')
    except (OSError, ValueError, TypeError, KeyError, binascii.Error, subprocess.SubprocessError):
        parser.exit(1, 'Unable to validate or provision the R202 test configuration. Check the local values and tools.\n')
    print('R202 test material written to the Demo sandbox. Relaunch the Demo to reconnect.')


if __name__ == '__main__':
    main()
