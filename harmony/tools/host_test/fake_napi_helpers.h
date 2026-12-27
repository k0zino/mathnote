// Driver helpers exposed by fake_napi.cpp for the host test.
#ifndef MATHNOTE_FAKE_NAPI_HELPERS_H
#define MATHNOTE_FAKE_NAPI_HELPERS_H

#include <string>
#include <vector>

#include "napi/native_api.h"

napi_module* FakeNapiRegisteredModule();
napi_env FakeNapiNewEnv();
void FakeNapiDeleteEnv(napi_env env);
napi_value FakeNapiNewNumber(napi_env env, double value);
napi_value FakeNapiNewArray(napi_env env, const std::vector<double>& values);
napi_value FakeNapiNewArrayWithBadSlot(napi_env env, const std::vector<double>& values, size_t bad_slot);
napi_value FakeNapiNewObject(napi_env env);
napi_value FakeNapiGetProp(napi_env env, napi_value object, const char* name);
napi_value FakeNapiCall(napi_env env, napi_value function, const std::vector<napi_value>& args);
bool FakeNapiIsArray(napi_value value);
bool FakeNapiIsNumber(napi_value value);
std::vector<double> FakeNapiReadNumberArray(napi_value value);
bool FakeNapiHasError(napi_env env);
std::string FakeNapiErrorMessage(napi_env env);
void FakeNapiClearError(napi_env env);

#endif  // MATHNOTE_FAKE_NAPI_HELPERS_H
