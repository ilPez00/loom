def div(x, y):
    return x // y if y != 0 else None
def handle_div(request):
    x, y = request['operands']
    result = div(x, y)
    add_result_to_request(request, result)