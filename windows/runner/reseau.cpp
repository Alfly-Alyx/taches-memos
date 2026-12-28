#include "reseau.h"

#include <netlistmgr.h>
#include <windows.h>

#include <winrt/base.h>

bool ConnexionLimitee() {
  winrt::com_ptr<INetworkCostManager> gestionnaire;
  if (FAILED(::CoCreateInstance(CLSID_NetworkListManager, nullptr, CLSCTX_ALL,
                                IID_PPV_ARGS(gestionnaire.put())))) {
    return false;
  }
  DWORD cout = 0;
  if (FAILED(gestionnaire->GetCost(&cout, nullptr))) return false;
  return (cout & (NLM_CONNECTION_COST_FIXED | NLM_CONNECTION_COST_VARIABLE |
                  NLM_CONNECTION_COST_ROAMING |
                  NLM_CONNECTION_COST_OVERDATALIMIT)) != 0;
}
