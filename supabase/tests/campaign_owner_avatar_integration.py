"""Profile photos are exposed only for published, active tasks of other members."""
import base64
import struct
import subprocess
import zlib
import sys

DB = sys.argv[1]
OWNER = '32b7db30-1a65-45e7-aa5f-9c8616442001'
VIEWER = '32b7db30-1a65-45e7-aa5f-9c8616442002'
TASK = '32b7db30-1a65-45e7-aa5f-9c8616442003'
LOOKUP = f"select coalesce(public.task_campaign_owner_photo('{TASK}'),'none')"


def sql(statement, user=None, role=None, fails=False):
    if user:
        role = 'authenticated'
        statement = f"select set_config('request.jwt.claim.sub','{user}',false); " + statement
    if role:
        statement = f'set role {role}; ' + statement
    result = subprocess.run(
        ['psql', '-XqAt', '-v', 'ON_ERROR_STOP=1', '-d', DB, '-c', statement],
        capture_output=True, text=True,
    )
    assert (result.returncode != 0) == fails, result.stderr or result.stdout
    return (result.stdout.strip().splitlines() or [''])[-1]


def png_chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))


header = b'\x89PNG\r\n\x1a\n' + png_chunk(b'IHDR', struct.pack('>IIBBBBB', 1, 1, 8, 2, 0, 0, 0))
pixels = png_chunk(b'IDAT', zlib.compress(b'\x00\x22\x33\x44')) + png_chunk(b'IEND', b'')
photo = base64.b64encode(header + png_chunk(b'tEXt', b'Location\x00private') + pixels).decode()

# Synthetic JPEG segments include metadata before and between image scans.
def segment(marker, payload):
    return bytes([0xff, marker]) + struct.pack('>H', 2 + len(payload)) + payload

jpeg_header = bytes.fromhex('ffd8')
frame = segment(0xc2, bytes.fromhex('080001000101011100'))
scan = segment(0xda, bytes.fromhex('01010000003f')) + bytes.fromhex('a0ff00b2ffd0c3')
end = bytes.fromhex('ffd9')
jpeg = jpeg_header + segment(0xe1, b'private exif') + frame + scan + segment(0xfe, b'private comment') + scan + end + b'private trailer'
jpeg_b64 = base64.b64encode(jpeg).decode()
jpeg_clean = (jpeg_header + frame + scan + scan + end).hex()

sql(f"""insert into auth.users(id) values ('{OWNER}'),('{VIEWER}');
insert into growth_internal.profile_photos(user_id,mime_type,data_base64)
values ('{OWNER}','image/png','{photo}'),('{VIEWER}','image/png','viewer-photo');
insert into public.campaigns(id,"ownerId",type,link,requested,remaining,status)
values ('{TASK}','{OWNER}','follow','https://www.instagram.com/example/',3,3,'active');""")
assert sql(LOOKUP, VIEWER) == 'none'
assert sql(LOOKUP, OWNER) == 'none'
sql(f"""update public.campaigns set "createdAt"=now()-interval '2 minutes' where id='{TASK}'""")
assert sql(f"select encode(decode(public.task_campaign_owner_photo('{TASK}'),'base64'),'hex')", VIEWER) == (header + pixels).hex()
assert sql("select replace(public.profile_photo(), chr(10), '')", OWNER) == photo
sql(f"update growth_internal.profile_photos set mime_type='image/jpeg',data_base64='{jpeg_b64}' where user_id='{OWNER}'")
assert sql(f"select encode(decode(public.task_campaign_owner_photo('{TASK}'),'base64'),'hex')", VIEWER) == jpeg_clean
assert sql(LOOKUP, OWNER) == 'none'
assert sql("select public.profile_photo()", VIEWER) == 'viewer-photo'
assert sql(f"select public.task_campaign_owner_photo('{OWNER}') is null", VIEWER) == 't'
sql(LOOKUP, role='anon', fails=True)
sql("select * from growth_internal.profile_photos", VIEWER, fails=True)

for changes in ('paused=true', "paused=false,status='completed'", "status='cancelled'"):
    sql(f"update public.campaigns set {changes} where id='{TASK}'")
    assert sql(LOOKUP, VIEWER) == 'none'

sql(f"""update public.campaigns set status='active' where id='{TASK}';
insert into public.user_access(user_id,blocked) values ('{OWNER}',true);""")
assert sql(LOOKUP, VIEWER) == 'none'
sql(f"update public.user_access set blocked=false where user_id='{OWNER}'")
sql(f"insert into public.user_access(user_id,blocked) values ('{VIEWER}',true)")
sql(LOOKUP, VIEWER, fails=True)
sql(f"""update public.user_access set blocked=false where user_id='{VIEWER}';
delete from growth_internal.profile_photos where user_id='{OWNER}';""")
assert sql(LOOKUP, VIEWER) == 'none'
print('PASS: campaign publication, access, and private profile photo boundaries')
