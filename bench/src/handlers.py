div:
    def __init__(self, dividend, divisor):
        self.dividend = dividend
        self.divisor = divisor
    def execute(self):
        if self.divisor == 0:
            return None
        else:
            return self.dividend / self.divisor