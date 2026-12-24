from asc import API
from pathlib import Path
import hashlib, urllib.request, os, time, base64
api = API()
app = '6841670770'
def get(path, **query):
    return api.request('GET',path,query=query)['data']
def post(kind, attributes, **relationships):
    data = {'type':kind,'attributes':attributes,'relationships':{k:{'data':{'type':t,'id':i}} for k,(t,i) in relationships.items()}}
    return api.request('POST','/'+kind,{'data':data})['data']
def patch(kind, id, **attributes):
    return api.request('PATCH','/'+kind+'/'+id,{'data':{'type':kind,'id':id,'attributes':attributes}})['data']
def select(platform, number):
    versions = get('/apps/'+app+'/appStoreVersions', **{'filter[platform]':platform})
    v = next(x for x in versions if x['attributes']['versionString']=='1.1.0')
    state = v['attributes']['appStoreState']
    print(platform,state,flush=True)
    if state not in ('REJECTED','PREPARE_FOR_SUBMISSION','READY_FOR_REVIEW','DEVELOPER_REJECTED'):
        return None
    subs = get('/apps/'+app+'/reviewSubmissions',**{'filter[platform]':platform})
    if any(x['attributes']['state'] not in ('COMPLETE','CANCELED','UNRESOLVED_ISSUES','READY_FOR_REVIEW') for x in subs):
        print('Review in progress, skipping',platform)
        return None
    builds = get('/builds',**{'filter[app]':app,'filter[version]':number,'include':'preReleaseVersion'})
    for b in builds:
        details = get('/builds/'+b['id']+'/preReleaseVersion')['attributes']
        if details['platform']==platform and details['version']=='1.1.0':
            assert b['attributes']['processingState']=='VALID' and not b['attributes']['expired']
            print('Build',number,b['id'],b['attributes']['usesNonExemptEncryption'],flush=True)
            return v,b
    raise RuntimeError('No matching build')
def prepare(platform,number):
    pair = select(platform,number)
    if not pair: return
    v,b = pair
    path = '/appStoreVersions/'+v['id']
    detail = get(path+'/appStoreReviewDetail')
    notes = """eNet Remote is an independent remote control for owners of an older Gira or JUNG eNet Mobile Gate. It lets them operate blinds, lights and switches from their own local network. It does not support the eNet SMART HOME Server.

No login, sample file or account is required. In Einstellungen (Settings), choose Demo ohne Gateway to see sample actors and a group without any hardware. The demo is read-only. For a live test, join the same Wi-Fi network as the Mobile Gate, enter the gateway's local IP address and port 9050 in Einstellungen or select Gateway im WLAN suchen, then Verbinden. In Aktoren, use Öffnen/Schließen for blinds or Ein/Aus for switches. Drag a slider and release it to send the target value.

The app communicates directly with the Mobile Gate via the local network. Apple StoreKit handles purchases and restoration. There is no cloud service, third-party account, analytics service or user-generated content. The same functionality is available in all regions. The app is independent of the manufacturers and does not provide a regulated service.

Individual controls are free. eNet Remote Pro offers a free seven-day trial and a one-time permanent unlock. Pro enables groups and hiding individual actors. Tap eNet Remote Pro to start the trial, buy or restore. With Pro, choose Neue Gruppe, name the group, select a device type and at least two compatible actors, then Sichern. Use the switches under In der Einzelansicht anzeigen to hide individual actors."""
    if platform=='MAC_OS':
        notes += """

On macOS, click the window-shade symbol in the menu bar, then select Aktoren or Einstellungen. All controls are inside the menu bar panel. Right-click a device to add it to Favorites. Use Beenden to quit. The app has no Dock icon."""
        loc = get(path+'/appStoreVersionLocalizations')[0]
        if not loc['attributes']['description']:
            description = """Mit eNet Remote steuerst du Rollläden, Dimmer und Schaltaktoren direkt in der macOS-Menüleiste. Die App verbindet sich im lokalen Netzwerk mit deinem älteren Gira oder JUNG eNet Mobile Gate. Du brauchst kein zusätzliches Benutzerkonto.

Klicke auf das Rollladen-Symbol in der Menüleiste, um die Aktoren zu sehen. Markiere häufig genutzte Geräte per Rechtsklick als Favoriten. Die Einstellungen und die Gruppenverwaltung findest du ebenfalls im Menü.

Einzelne Aktoren kannst du dauerhaft kostenlos steuern. Mit eNet Remote Pro kannst du Aktoren zu Gruppen zusammenfassen und einzelne Geräte in der Übersicht ausblenden. Pro lässt sich sieben Tage kostenlos testen und danach per Einmalkauf dauerhaft freischalten.

eNet Remote ist ein unabhängiges Projekt für das ältere eNet Mobile Gate. Der eNet SMART HOME Server wird nicht unterstützt."""
            patch('appStoreVersionLocalizations',loc['id'],description=description)
        print('Mac localization',loc['id'])
    else:
        notes += """

On iOS, tap the lock or plus button in Aktoren or open Einstellungen > eNet Remote Pro. The attached recording demonstrates the real gateway and the Pro workflow on a physical iPhone."""
    if detail['attributes']['notes']!=notes:
        patch('appStoreReviewDetails',detail['id'],notes=notes)
    selected = get(path+'/build')
    if not selected or selected['id']!=b['id']:
        api.request('PATCH',path+'/relationships/build',{'data':{'type':'builds','id':b['id']}})
    print('Prepared',platform,get(path+'/build')['attributes']['version'],len(get(path+'/appStoreReviewDetail')['attributes']['notes']))
    for sub in get('/apps/'+app+'/reviewSubmissions',**{'filter[platform]':platform}):
        if sub['attributes']['state'] in ('UNRESOLVED_ISSUES','READY_FOR_REVIEW'):
            print('Submission',sub['id'],sub['attributes']['state'])
            for item in get('/reviewSubmissions/'+sub['id']+'/items',include='appStoreVersion,inAppPurchaseVersion'):
                print('Item',item['attributes']['state'],{k:v.get('data') for k,v in item.get('relationships',{}).items() if v.get('data')})
    return v,detail

def asset(kind, parent, parent_id, name, tag, count, checksum):
    source = b''.join(base64.b64decode(os.environ.pop(f'ENET_REVIEW_{tag}_{n:02d}')) for n in range(count))
    assert hashlib.sha256(source).hexdigest()==checksum
    path = '/'+parent+'s/'+parent_id+'/'+kind
    existing = get(path)
    if any(x['attributes']['fileName']==name and x['attributes']['assetDeliveryState']['state']=='COMPLETE' for x in existing):
        return
    rec = post(kind,{'fileSize':len(source),'fileName':name},**{parent:(parent+'s',parent_id)})
    for op in rec['attributes']['uploadOperations']:
        start = op['offset']
        chunk = source[start:start+op['length']]
        headers = {h['name']:h['value'] for h in op['requestHeaders']}
        req = urllib.request.Request(op['url'],data=chunk,headers=headers,method=op['method'])
        with urllib.request.urlopen(req,timeout=90) as response:
            print('Transferred',len(chunk),response.status)
    patch(kind,rec['id'],uploaded=True,sourceFileChecksum=hashlib.md5(source).hexdigest())
    for _ in range(24):
        state = get('/'+kind+'/'+rec['id'])['attributes']['assetDeliveryState']
        if state['state']=='COMPLETE':
            print('Attachment complete',name)
            return
        if state['state']=='FAILED': raise RuntimeError(state)
        time.sleep(5)
    raise RuntimeError('Still processing')

result = prepare('MAC_OS','125')
if result:
    v,detail = result
    loc = get('/appStoreVersions/'+v['id']+'/appStoreVersionLocalizations')[0]
    sets = get('/appStoreVersionLocalizations/'+loc['id']+'/appScreenshotSets')
    ss = next((x for x in sets if x['attributes']['screenshotDisplayType']=='APP_DESKTOP'),None)
    if not ss:
        ss = post('appScreenshotSets',{'screenshotDisplayType':'APP_DESKTOP'},appStoreVersionLocalization=('appStoreVersionLocalizations',loc['id']))
    asset('appScreenshots','appScreenshotSet',ss['id'],'eNet-Mac.jpg','MAC',9,'6cd0648538e80f327a32d708b4770bc15f49aaf9b8cc979cb7f1f03ed95a9126')

prepare('IOS','109')
