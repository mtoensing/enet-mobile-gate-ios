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
for platform,number in [('IOS','109'),('MAC_OS','125')]:
    pair = select(platform,number)
    if not pair: continue
    v,b = pair
    path = '/appStoreVersions/'+v['id']
    detail = get(path+'/appStoreReviewDetail')
    print('Detail',detail['id'],len(detail['attributes']['notes'] or ''))
    print('Build info',b['attributes']['processingState'])
    for loc in get(path+'/appStoreVersionLocalizations'):
        print('Localization',loc['attributes']['locale'],loc['attributes']['description'])
    for sub in get('/apps/'+app+'/reviewSubmissions',**{'filter[platform]':platform}):
        if sub['attributes']['state'] in ('UNRESOLVED_ISSUES','READY_FOR_REVIEW'):
            print('Submission',sub['id'],sub['attributes']['state'])
            for item in get('/reviewSubmissions/'+sub['id']+'/items',include='appStoreVersion,inAppPurchaseV2'):
                print('Item',item['attributes']['state'],{k:v.get('data') for k,v in item.get('relationships',{}).items() if v.get('data')})
