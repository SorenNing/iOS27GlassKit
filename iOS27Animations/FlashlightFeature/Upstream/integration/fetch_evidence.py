from pathlib import Path
import urllib.request,json,concurrent.futures
out=Path('/var/minis/workspace/LiquidFlashlight27/integration/evidence');out.mkdir(exist_ok=True)
base='https://raw.githubusercontent.com/MTACS/iOS-17-Runtime-Headers/main/'
groups={
'PrivateFrameworks/SpringBoard.framework/':['SBSystemApertureController','SBSystemApertureViewController','SBSystemApertureElement','SBSystemApertureElementSource','SBFlashlightElement','SBFlashlightActivityElement','SBFlashlightActivityManager','SBSystemApertureContext','SpringBoard','SBMainDisplaySceneManager','SBSystemApertureStateDump'],
'PrivateFrameworks/SpringBoardUI.framework/':['SBUIFlashlightController'],
'PrivateFrameworks/SpringBoardUIServices.framework/':['SBUISystemApertureCAPackageContentProvider','SBUISystemApertureTextContentProvider','SBUISystemApertureContentProvider','SBUISystemApertureAssertion','SBUISystemApertureLayoutMetrics'],
'protocols/':['SBSystemApertureElement','SBSystemApertureContextProviding','SBSystemApertureContextAccepting','SBSystemApertureLayoutHost','SBSystemApertureElementHost','SBSystemApertureActivityHost','SBSystemApertureLayoutCustomizing','SBUISystemApertureContentViewContaining','SBSystemApertureGestureCustomizing','SBUIFlashlightObserver','SBSystemApertureViewProviding','SBSystemApertureActivityElement','SBSystemApertureSuppressible','SBSystemApertureGestureHandler']}
def get(pair):
 path,n=pair
 try:
  data=urllib.request.urlopen(base+path+n+'.h',timeout=25).read();(out/(n+('-protocol' if path=='protocols/' else '')+'.h')).write_bytes(data);return path+n+': OK'
 except Exception as e:return path+n+': '+str(e)
with concurrent.futures.ThreadPoolExecutor(max_workers=5) as ex:print('\n'.join(ex.map(get,[(p,n) for p,ns in groups.items() for n in ns])))
(out/'SOURCE.txt').write_text('iOS 17.0.3 runtime headers, NOT a verified 17.2.1 dump.\n'+base+'\nRuntime method encodings must be checked before calls.\n')
