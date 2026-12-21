from pathlib import Path
import urllib.request,concurrent.futures
out=Path('/var/minis/workspace/LiquidFlashlight27/integration/evidence')
base='https://raw.githubusercontent.com/MTACS/iOS-17-Runtime-Headers/main/'
pairs=[('PrivateFrameworks/SpringBoard.framework/',n) for n in ['SBSystemApertureProvidedContentElement','SBSystemApertureElementBase','SBSystemApertureElement','SBWindowScene','SBWindowSceneManager']]+[('protocols/',n) for n in ['SAElement','SAElementIdentifying','SAActivityBehavior','SAActivityHosting','SAElementHosting','SALayoutHosting','SALayoutParticipant','SAViewProviding','SAGestureHandling','SBSystemApertureGestureHandling','SAInvalidatable','SAAutomaticallyInvalidatable','SBUISystemApertureContentViewProviding','SBUISystemApertureContentProviding','SAAlertingBehavior','SAAlertingHosting']]
def get(pair):
 p,n=pair
 try:
  data=urllib.request.urlopen(base+p+n+'.h',timeout=25).read();(out/(n+('-protocol' if p=='protocols/' else '')+'.h')).write_bytes(data);return n+': OK'
 except Exception as e:return n+': '+str(e)
with concurrent.futures.ThreadPoolExecutor(max_workers=5) as ex:print('\n'.join(ex.map(get,pairs)))
