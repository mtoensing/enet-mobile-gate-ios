from asc import API
api = API()
app = '/apps/6841670770'
def get(path, **query):
    try:
        return api.request('GET', path, query=query)['data']
    except RuntimeError as err:
        print(str(err)[:220])
        return []
def show(label, item, *names):
    print(label, item['id'], *(item['attributes'].get(k) for k in names))
for sub in get(app+'/reviewSubmissions', limit='20'):
    show('Review', sub, 'platform','state','submittedDate')
    if sub['attributes']['state'] not in ['COMPLETE','CANCELED']:
        for item in get('/reviewSubmissions/'+sub['id']+'/items'):
            show('Item',item,'state')
            print('links', {k:v.get('data') for k,v in item.get('relationships',{}).items() if v.get('data')})
for iap in get(app+'/inAppPurchasesV2'):
    show('IAP',iap,'productId','state')
for v in get(app+'/appStoreVersions', limit='20'):
    show('Version',v,'platform','versionString','appStoreState','appVersionState','copyright','releaseType')
    if v['attributes']['versionString'] != '1.1.0': continue
    path = '/appStoreVersions/'+v['id']
    build = get(path+'/build')
    if build: show('Build',build,'version','processingState','usesNonExemptEncryption')
    details = get(path+'/appStoreReviewDetail')
    if details:
        print('review fields',[(k,bool(v)) for k,v in details['attributes'].items()])
        for x in get('/appStoreReviewDetails/'+details['id']+'/appStoreReviewAttachments'):
            show('Attachment',x,'fileName','assetDeliveryState')
    for loc in get(path+'/appStoreVersionLocalizations'):
        show('Locale',loc,'locale','supportUrl','marketingUrl','keywords')
        print('description length',len(loc['attributes'].get('description') or ''))
        for ss in get('/appStoreVersionLocalizations/'+loc['id']+'/appScreenshotSets'):
            show('Set',ss,'screenshotDisplayType')
            for pic in get('/appScreenshotSets/'+ss['id']+'/appScreenshots'):
                show('Screenshot',pic,'fileName','assetDeliveryState')
for b in get(app+'/builds',limit='12',sort='-uploadedDate'):
    show('Latest',b,'version','processingState','expired')
