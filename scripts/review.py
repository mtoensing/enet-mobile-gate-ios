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
def submit_mac():
    platform = 'MAC_OS'
    pair = select(platform,'125')
    if not pair: return
    version,build = pair
    path = '/appStoreVersions/'+version['id']
    assert get(path+'/build')['id']==build['id']
    loc = get(path+'/appStoreVersionLocalizations')[0]
    assert loc['attributes']['description']
    sets = get('/appStoreVersionLocalizations/'+loc['id']+'/appScreenshotSets')
    assert any(pic['attributes']['assetDeliveryState']['state']=='COMPLETE' for ss in sets for pic in get('/appScreenshotSets/'+ss['id']+'/appScreenshots'))
    drafts = [s for s in get('/apps/'+app+'/reviewSubmissions',**{'filter[platform]':platform}) if s['attributes']['state']=='READY_FOR_REVIEW']
    assert len(drafts)<=1
    sub = drafts[0] if drafts else post('reviewSubmissions',{'platform':platform},app=('apps',app))
    print('Mac submission',sub['id'],flush=True)
    items = get('/reviewSubmissions/'+sub['id']+'/items',include='appStoreVersion')
    if not items:
        post('reviewSubmissionItems',{},reviewSubmission=('reviewSubmissions',sub['id']),appStoreVersion=('appStoreVersions',version['id']))
    else:
        assert len(items)==1 and items[0]['relationships']['appStoreVersion']['data']['id']==version['id']
    assert get('/reviewSubmissions/'+sub['id'])['attributes']['state']=='READY_FOR_REVIEW'
    result = patch('reviewSubmissions',sub['id'],submitted=True)
    print('Submitted',result['attributes']['state'],flush=True)
    print('Verified',get('/reviewSubmissions/'+sub['id'])['attributes']['state'],get(path)['attributes']['appStoreState'],get(path+'/build')['attributes']['version'])

submit_mac()
