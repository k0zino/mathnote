// Host-side test double for the tiny NAPI subset used by ink_napi.cpp.
// Also exposes helpers (fake_napi_* functions) for the host test driver.

#include "napi/native_api.h"

#include <cstring>
#include <memory>
#include <string>
#include <utility>
#include <vector>

enum class FakeKind : int {
  Undefined = 0,
  Null,
  Boolean,
  Number,
  String,
  Array,
  Function,
  Object,
};

struct napi_value__ {
  FakeKind kind = FakeKind::Undefined;
  double number = 0.0;
  bool boolean = false;
  std::string text;
  std::vector<napi_value> items;
  napi_callback callback = nullptr;
  std::vector<std::pair<std::string, napi_value>> props;
};

struct napi_env__ {
  bool has_error = false;
  std::string error_code;
  std::string error_message;
  std::vector<std::unique_ptr<napi_value__>> heap;
};

struct napi_callback_info__ {
  std::vector<napi_value> args;
  napi_value this_arg = nullptr;
};

namespace {

napi_value NewValue(napi_env env, FakeKind kind, bool record = true) {
  auto* value = new napi_value__();
  value->kind = kind;
  if (record) {
    env->heap.emplace_back(value);
  }
  return value;
}

bool IsNumber(napi_value value) {
  // Accept numeric strings? No: NAPI requires real numbers.
  return value != nullptr && value->kind == FakeKind::Number;
}

napi_module* g_registered_module = nullptr;

}  // namespace

extern "C" {

napi_status napi_is_array(napi_env, napi_value value, bool* result) {
  if (result == nullptr) return napi_invalid_arg;
  *result = value != nullptr && value->kind == FakeKind::Array;
  return napi_ok;
}

napi_status napi_get_array_length(napi_env, napi_value value, uint32_t* result) {
  if (value == nullptr || value->kind != FakeKind::Array || result == nullptr) return napi_array_expected;
  *result = static_cast<uint32_t>(value->items.size());
  return napi_ok;
}

napi_status napi_get_element(napi_env, napi_value object, uint32_t index, napi_value* result) {
  if (object == nullptr || object->kind != FakeKind::Array || result == nullptr) return napi_array_expected;
  if (index >= object->items.size()) return napi_invalid_arg;
  *result = object->items[index];
  return napi_ok;
}

napi_status napi_set_element(napi_env, napi_value object, uint32_t index, napi_value value) {
  if (object == nullptr || object->kind != FakeKind::Array || value == nullptr) return napi_array_expected;
  if (index >= object->items.size()) object->items.resize(index + 1, nullptr);
  object->items[index] = value;
  return napi_ok;
}

napi_status napi_create_array_with_length(napi_env env, size_t length, napi_value* result) {
  if (result == nullptr) return napi_invalid_arg;
  napi_value array = NewValue(env, FakeKind::Array);
  array->items.assign(length, nullptr);
  *result = array;
  return napi_ok;
}

napi_status napi_create_double(napi_env env, double value, napi_value* result) {
  if (result == nullptr) return napi_invalid_arg;
  napi_value number = NewValue(env, FakeKind::Number);
  number->number = value;
  *result = number;
  return napi_ok;
}

napi_status napi_create_int32(napi_env env, int32_t value, napi_value* result) {
  return napi_create_double(env, static_cast<double>(value), result);
}

napi_status napi_get_value_double(napi_env, napi_value value, double* result) {
  if (!IsNumber(value) || result == nullptr) return napi_number_expected;
  *result = value->number;
  return napi_ok;
}

napi_status napi_get_value_int32(napi_env, napi_value value, int32_t* result) {
  if (!IsNumber(value) || result == nullptr) return napi_number_expected;
  *result = static_cast<int32_t>(value->number);
  return napi_ok;
}

napi_status napi_throw_type_error(napi_env env, const char* code, const char* msg) {
  env->has_error = true;
  env->error_code = code != nullptr ? code : "";
  env->error_message = msg != nullptr ? msg : "";
  return napi_ok;
}

napi_status napi_get_cb_info(napi_env, napi_callback_info cbinfo, size_t* argc, napi_value* argv,
                             napi_value* this_arg, void** data) {
  if (cbinfo == nullptr || argc == nullptr) return napi_invalid_arg;
  const size_t count = *argc < cbinfo->args.size() ? *argc : cbinfo->args.size();
  if (argv != nullptr) {
    for (size_t i = 0; i < count; ++i) argv[i] = cbinfo->args[i];
  }
  *argc = count;
  if (this_arg != nullptr) *this_arg = cbinfo->this_arg;
  if (data != nullptr) *data = nullptr;
  return napi_ok;
}

napi_status napi_define_properties(napi_env, napi_value object, size_t property_count,
                                   const napi_property_descriptor* properties) {
  if (object == nullptr || object->kind != FakeKind::Object) return napi_object_expected;
  for (size_t i = 0; i < property_count; ++i) {
    const napi_property_descriptor& desc = properties[i];
    auto* fn = new napi_value__();
    fn->kind = FakeKind::Function;
    fn->text = desc.utf8name != nullptr ? desc.utf8name : "";
    fn->callback = desc.method;
    object->props.emplace_back(fn->text, fn);
  }
  return napi_ok;
}

void napi_module_register(napi_module* mod) {
  g_registered_module = mod;
}

}  // extern "C"

// ---- Driver helpers (not part of NAPI) ----

napi_module* FakeNapiRegisteredModule() {
  return g_registered_module;
}

napi_env FakeNapiNewEnv() {
  return new napi_env__();
}

void FakeNapiDeleteEnv(napi_env env) {
  delete env;
}

napi_value FakeNapiNewNumber(napi_env env, double value) {
  napi_value number = nullptr;
  napi_create_double(env, value, &number);
  return number;
}

napi_value FakeNapiNewArray(napi_env env, const std::vector<double>& values) {
  napi_value array = nullptr;
  napi_create_array_with_length(env, values.size(), &array);
  for (size_t i = 0; i < values.size(); ++i) {
    napi_value number = nullptr;
    napi_create_double(env, values[i], &number);
    array->items[i] = number;
  }
  return array;
}

napi_value FakeNapiNewArrayWithBadSlot(napi_env env, const std::vector<double>& values, size_t bad_slot) {
  napi_value array = FakeNapiNewArray(env, values);
  if (bad_slot < array->items.size()) {
    array->items[bad_slot] = nullptr;  // non-number slot
  }
  return array;
}

napi_value FakeNapiNewObject(napi_env env) {
  return NewValue(env, FakeKind::Object, true);
}

napi_value FakeNapiGetProp(napi_env, napi_value object, const char* name) {
  for (const auto& entry : object->props) {
    if (entry.first == name) return entry.second;
  }
  return nullptr;
}

napi_value FakeNapiCall(napi_env env, napi_value function, const std::vector<napi_value>& args) {
  if (function == nullptr || function->kind != FakeKind::Function || function->callback == nullptr) {
    return nullptr;
  }
  auto* info = new napi_callback_info__();
  info->args = args;
  info->this_arg = nullptr;
  // Deliberately leak `info` (small, test-only); the env owns values.
  (void)env;
  return function->callback(env, info);
}

bool FakeNapiIsArray(napi_value value) {
  return value != nullptr && value->kind == FakeKind::Array;
}

bool FakeNapiIsNumber(napi_value value) {
  return IsNumber(value);
}

std::vector<double> FakeNapiReadNumberArray(napi_value value) {
  std::vector<double> out;
  if (!FakeNapiIsArray(value)) return out;
  for (napi_value item : value->items) {
    if (IsNumber(item)) {
      out.push_back(item->number);
    } else {
      out.push_back(-123456.0);  // marker for a non-number slot
    }
  }
  return out;
}

bool FakeNapiHasError(napi_env env) {
  return env->has_error;
}

std::string FakeNapiErrorMessage(napi_env env) {
  return env->error_message;
}

void FakeNapiClearError(napi_env env) {
  env->has_error = false;
  env->error_code.clear();
  env->error_message.clear();
}
